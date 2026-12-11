# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Post-route geometry patches (data: src/${proj_name}_route_patches.tcl).
# pnr_apply_route_patches decodes each listed net's wire into DEF-like items
# (segments, vias, rects), applies the edits, and rebuilds the wire with one
# path per item, the way the DEF reader builds it. A net whose edits do not
# all match is left untouched.

# Decode a dbWire into a list of items:
#   {seg <layer> x1 y1 x2 y2 ext1 ext2}  (endpoints in decode order)
#   {via <layer> x y <via> tech|block}
#   {rect <layer> x y dx1 dy1 dx2 dy2}
# Returns {} plus an error message for anything it does not rebuild
# (non-default rules, colors, virtual wires).
proc pnr_route_patch_decode {wire} {
    # dbWireDecoder::getRect returns through C++ references, which the Tcl
    # binding cannot take. The raw opcode stream holds the same numbers: a
    # RECT opcode (0x0e under the 0x1f mask) carries dx1 and is followed by
    # three operands dy1 dx2 dy2. The decoder's k-th RECT is the k-th here.
    set rects {}
    set n [$wire length]
    for {set i 0} {$i < $n} {incr i} {
        if { ([$wire getOpcode $i] & 0x1f) == 0x0e } {
            lappend rects [list [$wire getData $i] [$wire getData [expr {$i + 1}]] \
                [$wire getData [expr {$i + 2}]] [$wire getData [expr {$i + 3}]]]
        }
    }
    set dec [odb::dbWireDecoder]
    $dec begin $wire
    set items {}
    set layer {}
    set prev {}
    while 1 {
        set op [$dec next]
        switch -- $op {
            0 - 1 - 2 {
                # PATH, JUNCTION, SHORT: a new path; the next point starts it.
                set layer [[$dec getLayer] getName]
                if { [$dec getWireType] ne "ROUTED" } {
                    return [list {} "wire type [$dec getWireType]"]
                }
                set prev {}
            }
            4 - 5 {
                if { $op == 4 } {
                    lassign [$dec getPoint] x y
                    set ext {}
                } else {
                    lassign [$dec getPoint_ext] x y ext
                }
                if { $prev ne {} } {
                    lassign $prev px py pext
                    lappend items [list seg $layer $px $py $x $y $pext $ext]
                }
                set prev [list $x $y $ext]
            }
            6 - 7 {
                lassign $prev px py
                if { $op == 6 } {
                    set via [$dec getVia]
                    set kind block
                } else {
                    set via [$dec getTechVia]
                    set kind tech
                }
                lappend items [list via $layer $px $py [$via getName] $kind]
                set layer [[$via getTopLayer] getName]
                # A via is a point of the path: the next segment starts here.
                set prev [list $px $py {}]
            }
            8 {
                lassign $prev px py
                if { $rects eq {} } { return [list {} "more RECTs decoded than stored"] }
                set rects [lassign $rects r]
                lappend items [concat [list rect $layer $px $py] $r]
            }
            9 - 10 {
                # ITERM/BTERM connectivity hints: DEF does not carry them.
            }
            12 { break }
            default { return [list {} "decoder op $op"] }
        }
    }
    return [list $items {}]
}

# The key an edit's item is matched by: segments with sorted endpoints.
proc pnr_route_patch_key {item} {
    if { [lindex $item 0] eq "seg" } {
        lassign $item - layer x1 y1 x2 y2
        set a [list $x1 $y1]
        set b [list $x2 $y2]
        if { $x2 < $x1 || ($x2 == $x1 && $y2 < $y1) } { lassign [list $b $a] a b }
        return [concat $layer $a $b]
    }
    if { [lindex $item 0] eq "via" } {
        return [lrange $item 1 4]
    }
    return {}
}

# Turn an edit's item spec (`<layer> x1 y1 x2 y2` or `<layer> x y <via>`)
# into a decoded-style item, the via kind taken from the matched old item.
proc pnr_route_patch_item {spec kind} {
    if { [llength $spec] == 5 } {
        return [concat seg $spec [list {} {}]]
    }
    return [concat via $spec [list $kind]]
}

proc pnr_route_patch_encode {wire items} {
    set block [ord::get_db_block]
    set tech [ord::get_db_tech]
    set enc [odb::dbWireEncoder]
    $enc begin $wire
    foreach it $items {
        set layer [$tech findLayer [lindex $it 1]]
        switch -- [lindex $it 0] {
            seg {
                lassign $it - - x1 y1 x2 y2 e1 e2
                $enc newPath $layer ROUTED
                if { $e1 eq {} } { $enc addPoint $x1 $y1 } else { $enc addPoint $x1 $y1 $e1 }
                if { $e2 eq {} } { $enc addPoint $x2 $y2 } else { $enc addPoint $x2 $y2 $e2 }
            }
            via {
                lassign $it - - x y name kind
                $enc newPath $layer ROUTED
                $enc addPoint $x $y
                if { $kind eq "tech" } {
                    $enc addTechVia [$tech findVia $name]
                } else {
                    $enc addVia [$block findVia $name]
                }
            }
            rect {
                lassign $it - - x y dx1 dy1 dx2 dy2
                $enc newPath $layer ROUTED
                $enc addPoint $x $y
                $enc addRect $dx1 $dy1 $dx2 $dy2
            }
        }
    }
    $enc end
}

# Apply one net's edits. Returns "" on success, else why it was skipped.
proc pnr_route_patch_net {net_name edits} {
    set net [[ord::get_db_block] findNet $net_name]
    if { $net eq "NULL" || $net eq "" } { return "net not found" }
    set wire [$net getWire]
    if { $wire eq "NULL" || $wire eq "" } { return "net has no wire" }
    lassign [pnr_route_patch_decode $wire] items why
    if { $why ne "" } { return "cannot rebuild its wire ($why)" }

    set keys [lmap it $items { pnr_route_patch_key $it }]
    set replace [dict create]
    foreach edit $edits {
        lassign $edit old new
        set want [pnr_route_patch_key [pnr_route_patch_item $old {}]]
        set idx [lsearch -all -exact $keys $want]
        if { [llength $idx] != 1 } {
            return "`$old` matches [llength $idx] items, not 1"
        }
        set i [lindex $idx 0]
        if { [dict exists $replace $i] } { return "`$old` listed twice" }
        set kind [lindex [lindex $items $i] 5]
        dict set replace $i [expr { $new eq {} ? {} : [list [pnr_route_patch_item $new $kind]] }]
    }
    set out {}
    for {set i 0} {$i < [llength $items]} {incr i} {
        if { [dict exists $replace $i] } {
            lappend out {*}[dict get $replace $i]
        } else {
            lappend out [lindex $items $i]
        }
    }
    pnr_route_patch_encode $wire $out
    return ""
}

proc pnr_apply_route_patches {} {
    global proj_name openroad_dir
    set file [file join $openroad_dir src ${proj_name}_route_patches.tcl]
    if { ![file exists $file] } { return }
    set pnr_route_patches {}
    source $file
    dict for {net edits} $pnr_route_patches {
        set why [pnr_route_patch_net $net $edits]
        if { $why eq "" } {
            utl::report "Route patch: $net: applied [llength $edits] edit(s)"
        } else {
            utl::report "WARNING: route patch: $net skipped, $why (stale patch? see $file)"
        }
    }
}
