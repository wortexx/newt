# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# The core power ring on the pad ring (change public-io-ring, design D5; spec
# pad-ring "Every supply pad on its net").
#
# sg13g2_io pads carry their core supply as two rails, vdd and vss, that run
# through every pad, corner and filler and join by abutment. The core supply
# pads (sg13g2_IOPadVdd/IOPadVss) feed those rails from their bondpads; the
# core ring takes power from the rails through the straps drawn here. So:
#   - every core supply pad's vdd and vss pins must be on VDD and VSS (the pad
#     ring joined the chip's nets, not abutment nets of its own), and
#   - each net needs straps from the core ring into the pad ring.
# pdn_check_core_pads logs the straps per die edge and errors on either
# failure.

# West/east straps (change public-io-ring, design D5; the user's decision of
# 2026-12-01). pdngen -connect_to_pads drew no straps on the west and east
# edges, where the core ring's segments are TopMetal2, a vertical layer. Those
# edges' core supply pads would reach the ring only along the pad-ring rails
# (~0.735 mOhm/um), so they would carry little current. This draws one strap per
# west/east core supply pad, where its current enters the rails:
#   - sg13g2_IOPadVdd: TopMetal2 from the cell's TopMetal2 vdd pin (141.5-156.5
#     um from its outer edge; only IOPadVdd has vdd on TopMetal2) to the outer,
#     VDD ring segment - one layer, no via;
#   - sg13g2_IOPadVss: TopMetal1 from the cell's vss rail (160-178 um) under the
#     VDD ring to the inner, VSS ring segment, with a TopVia2EWNS array on the
#     overlap.
# The VDD strap spans 10-70 um of the pad's 80 um width; the VSS strap is split
# into strips between pdngen's VDD via pads under the VDD ring, within 2-78 um
# (nothing else on those layers there in the sg13g2_io cells, checked on their
# GDS). Errors if a strap would overlap another net's special wiring on its layer.
proc pdn_ring_segment { net side } {
    # The ring's segment on the given side (cached): on the west/east sides
    # the tallest TopMetal2 box of the net outside the core on that side, on
    # the south/north sides the widest TopMetal1 box.
    global pdn_ring_segment_cache
    if { [info exists pdn_ring_segment_cache($net,$side)] } { return $pdn_ring_segment_cache($net,$side) }
    set block [ord::get_db_block]
    set core [$block getCoreArea]
    set layer [expr {$side in {W E} ? "TopMetal2" : "TopMetal1"}]
    set best {}
    set bestL 0
    foreach swire [[$block findNet $net] getSWires] {
        foreach w [$swire getWires] {
            if { [$w isVia] || [[$w getTechLayer] getName] ne $layer } { continue }
            switch -- $side {
                W { if { [$w xMax] > [$core xMin] } { continue } }
                E { if { [$w xMin] < [$core xMax] } { continue } }
                S { if { [$w yMax] > [$core yMin] } { continue } }
                N { if { [$w yMin] < [$core yMax] } { continue } }
            }
            set len [expr {$side in {W E} ? [$w yMax] - [$w yMin] : [$w xMax] - [$w xMin]}]
            if { $len > $bestL } { set bestL $len; set best [list [$w xMin] [$w yMin] [$w xMax] [$w yMax]] }
        }
    }
    if { $best eq {} } { error "pad straps: no $net ring segment on the $side side" }
    set pdn_ring_segment_cache($net,$side) $best
    return $best
}

# Special wiring not wholly inside the core (the straps lie entirely in the
# margins), as {net layer x0 y0 x1 y1}.
proc pdn_margin_shapes {} {
    set block [ord::get_db_block]
    set core [$block getCoreArea]
    set shapes {}
    foreach net [$block getNets] {
        if { ![$net isSpecial] } { continue }
        foreach swire [$net getSWires] {
            foreach w [$swire getWires] {
                if { [$w xMin] >= [$core xMin] && [$w xMax] <= [$core xMax] &&
                     [$w yMin] >= [$core yMin] && [$w yMax] <= [$core yMax] } { continue }
                if { [$w isVia] } {
                    set v [$w getTechVia]
                    if { $v eq "NULL" } { set v [$w getBlockVia] }
                    set lays {}
                    foreach vb [$v getBoxes] {
                        set tl [$vb getTechLayer]
                        if { $tl ne "NULL" } { lappend lays [$tl getName] }
                    }
                } else {
                    set lays [list [[$w getTechLayer] getName]]
                }
                foreach l [lsort -unique $lays] {
                    lappend shapes [list [$net getName] $l [$w xMin] [$w yMin] [$w xMax] [$w yMax]]
                }
            }
        }
    }
    return $shapes
}

proc pdn_overlaps_other_nets { shapes net layer box } {
    lassign $box x0 y0 x1 y1
    foreach s $shapes {
        lassign $s n l sx0 sy0 sx1 sy1
        if { $n eq $net || $l ne $layer } { continue }
        if { $sx0 < $x1 && $sx1 > $x0 && $sy0 < $y1 && $sy1 > $y0 } {
            return "$n $sx0 $sy0 $sx1 $sy1"
        }
    }
    return ""
}

# A TopVia2EWNS array on swire over the overlap {ox0 oy0 ox1 oy1} of a
# TopMetal1 and a TopMetal2 shape of net. Existing TopVia2 cuts in shapes can
# already sit there: the overlap then connects through them, and no new cut may
# come within the cut spacing of an existing one (TV2.b) or overlap it (TV2.a).
# Returns {new cuts, 1 if a cut of net already sat in the overlap}.
proc pdn_via_array { swire net ox0 oy0 ox1 oy1 shapes } {
    set tech  [ord::get_db_tech]
    set dbu   [$tech getDbUnitsPerMicron]
    set via   [$tech findVia TopVia2EWNS]
    if { $via eq "NULL" } { error "pad straps: via TopVia2EWNS not in the tech LEF" }
    # TopVia2: 0.9 um cut, 1.06 um cut spacing, 1.96 um array pitch
    set pitch    [expr {round(1.96 * $dbu)}]
    set encl     [expr {round(0.95 * $dbu)}]
    set halfCut  [expr {round(0.45 * $dbu)}]
    set cutSpace [expr {round(1.06 * $dbu)}]
    set cutKeep  [expr {round(2.0 * $dbu)}]
    set existing 0
    set cuts {}
    foreach sh $shapes {
        lassign $sh n l sx0 sy0 sx1 sy1
        if { $l ne "TopVia2" } { continue }
        if { $sx0 >= $ox1 + $cutKeep || $sx1 <= $ox0 - $cutKeep || $sy0 >= $oy1 + $cutKeep || $sy1 <= $oy0 - $cutKeep } { continue }
        lappend cuts [list $sx0 $sy0 $sx1 $sy1]
        if { $n eq $net && $sx0 < $ox1 && $sx1 > $ox0 && $sy0 < $oy1 && $sy1 > $oy0 } { set existing 1 }
    }
    set vx0 [expr {$ox0 + $encl}]
    set vx1 [expr {$ox1 - $encl}]
    set vy0 [expr {$oy0 + $encl}]
    set vy1 [expr {$oy1 - $encl}]
    if { $vx1 < $vx0 } { set vx0 [expr {($ox0 + $ox1) / 2}]; set vx1 $vx0 }
    if { $vy1 < $vy0 } { set vy0 [expr {($oy0 + $oy1) / 2}]; set vy1 $vy0 }
    set own 0
    for { set vx $vx0 } { $vx <= $vx1 } { incr vx $pitch } {
        for { set vy $vy0 } { $vy <= $vy1 } { incr vy $pitch } {
            set clear 1
            foreach c $cuts {
                lassign $c cx0 cy0 cx1 cy1
                if { $vx - $halfCut - $cutSpace < $cx1 && $vx + $halfCut + $cutSpace > $cx0 &&
                     $vy - $halfCut - $cutSpace < $cy1 && $vy + $halfCut + $cutSpace > $cy0 } { set clear 0; break }
            }
            if { !$clear } { continue }
            odb::dbSBox_create $swire $via $vx $vy STRIPE
            incr own
            set px0 [expr {$own == 1 ? $vx : min($px0, $vx)}]
            set px1 [expr {$own == 1 ? $vx : max($px1, $vx)}]
            set py0 [expr {$own == 1 ? $vy : min($py0, $vy)}]
            set py1 [expr {$own == 1 ? $vy : max($py1, $vy)}]
        }
    }
    # One TopMetal1 box over the new cuts' TopMetal1 enclosures. They sit on
    # same-net TopMetal1 (the ring or the pad rail) but are 1.96 um apart, and
    # pdn_fill_same_net_gaps would otherwise fill every sub-1.64 um gap
    # between neighbours; the box leaves it only the real notches to find.
    if { $own > 0 } {
        set tm1 [$tech findLayer TopMetal1]
        foreach vb [$via getBoxes] {
            set vl [$vb getTechLayer]
            if { $vl eq "NULL" || [$vl getName] ne "TopMetal1" } { continue }
            set dir [expr {$px1 - $px0 >= $py1 - $py0 ? $odb::dbSBox_HORIZONTAL : $odb::dbSBox_VERTICAL}]
            odb::dbSBox_create $swire $tm1 [expr {$px0 + [$vb xMin]}] [expr {$py0 + [$vb yMin]}] \
                [expr {$px1 + [$vb xMax]}] [expr {$py1 + [$vb yMax]}] STRIPE $dir
        }
    }
    return [list $own $existing]
}

proc pdn_strap_side_pads {} {
    set block [ord::get_db_block]
    set tech  [ord::get_db_tech]
    set dbu   [$tech getDbUnitsPerMicron]
    set die   [$block getDieArea]
    set midX  [expr {([$die xMin] + [$die xMax]) / 2}]
    set tm1   [$tech findLayer TopMetal1]
    set tm2   [$tech findLayer TopMetal2]
    set um    [list apply {{dbu v} { expr {round($v * $dbu)} }} $dbu]

    set swire(VDD) [odb::dbSWire_create [$block findNet VDD] ROUTED]
    set swire(VSS) [odb::dbSWire_create [$block findNet VSS] ROUTED]
    set count [dict create VDD 0 VSS 0]
    set widths [dict create VDD {} VSS {}]
    set problems {}
    set shapes [pdn_margin_shapes]

    set space [{*}$um 1.64]
    set minW  [{*}$um 1.9]
    set connected 0
    set nv 0
    foreach inst [$block getInsts] {
        set master [[$inst getMaster] getName]
        switch -- $master {
            sg13g2_IOPadVdd { set net VDD; set layer $tm2; set from 141.5; set band {10 70} }
            sg13g2_IOPadVss { set net VSS; set layer $tm1; set from 160.0; set band {2 78} }
            default { continue }
        }
        set bb [$inst getBBox]
        # west/east pads only: 180 um deep in x
        if { [$bb xMax] - [$bb xMin] != [{*}$um 180] } { continue }
        set side [expr {[$bb xMin] < $midX ? "W" : "E"}]
        lassign [pdn_ring_segment $net $side] rx0 ry0 rx1 ry1
        if { $side eq "W" } {
            set x0 [expr {[$bb xMin] + [{*}$um $from]}]
            set x1 $rx1
        } else {
            set x0 $rx0
            set x1 [expr {[$bb xMax] - [{*}$um $from]}]
        }
        set by0 [expr {[$bb yMin] + [{*}$um [lindex $band 0]]}]
        set by1 [expr {[$bb yMin] + [{*}$um [lindex $band 1]]}]
        set lname [$layer getName]

        # Free y-intervals across the strap's x-span: the band minus every other
        # net's shape on this layer there, grown by the layer's spacing. Under
        # the VDD ring these are pdngen's TopMetal1 via pads (one per Metal1
        # rail, every 7.56 um), so the VSS strap becomes strips between them.
        set blocked {}
        foreach sh $shapes {
            lassign $sh n l sx0 sy0 sx1 sy1
            if { $n eq $net || $l ne $lname } { continue }
            if { $sx0 >= $x1 || $sx1 <= $x0 || $sy1 + $space <= $by0 || $sy0 - $space >= $by1 } { continue }
            lappend blocked [list [expr {$sy0 - $space}] [expr {$sy1 + $space}]]
        }
        set strips {}
        set y $by0
        foreach blk [lsort -integer -index 0 $blocked] {
            lassign $blk b0 b1
            if { $b0 - $y >= $minW } { lappend strips [list $y $b0] }
            if { $b1 > $y } { set y $b1 }
        }
        if { $by1 - $y >= $minW } { lappend strips [list $y $by1] }
        if { $strips eq {} } { lappend problems "[$inst getName] $net: no room for a $lname strap"; continue }

        foreach st $strips {
            lassign $st y0 y1
            set hit [pdn_overlaps_other_nets $shapes $net $lname [list $x0 $y0 $x1 $y1]]
            if { $hit ne "" } { lappend problems "[$inst getName] $net $lname strap overlaps $hit"; continue }
            odb::dbSBox_create $swire($net) $layer $x0 $y0 $x1 $y1 STRIPE
            if { $net eq "VSS" } {
                # TopVia2 array where the TopMetal1 strip meets the TopMetal2 ring
                lassign [pdn_via_array $swire($net) $net [expr {max($x0, $rx0)}] $y0 [expr {min($x1, $rx1)}] $y1 $shapes] own existing
                incr nv $own
                if { $own || $existing } { incr connected } else { lappend problems "[$inst getName] VSS strip at y [expr {$y0 / double($dbu)}] has no via to the ring" }
            }
        }
        dict incr count $net
        dict lappend widths $net [expr {[llength $strips]}]
    }
    utl::report "West/east pad straps: VDD [dict get $count VDD] pads (TopMetal2), VSS [dict get $count VSS] pads (TopMetal1 strips + TopVia2; strips per pad: [lsort -unique [dict get $widths VSS]], $connected strips connected, $nv new TopVia2)"
    if { $problems ne {} } {
        foreach p $problems { utl::report "  $p" }
        error "West/east pad straps: [llength $problems] problems"
    }
}

# North/south straps (change public-io-ring, design D5, revised 2026-12-02).
# pdngen -connect_to_pads drew these first, but its pad straps make it trim the
# core grid's TopMetal2 stripes back into the core, short of the ring (run
# 46724299360: 45 of 46 VDD stripes ended 3 um inside the core), so the core
# ring no longer uses it. Instead, every north/south 80 um IO cell gets one
# TopMetal2 strap per net, as pdngen drew them, from the cell's TopMetal1 rail
# to that net's TopMetal1 ring segment, with a TopVia2EWNS array at each end:
#   - VDD over 3-36 um of the cell's width, from the vdd rail (140-158 um from
#     the cell's outer edge; on sg13g2_IOPadVdd from its TopMetal2 vdd pin,
#     141.5-156.5 um, with no via) to the outer, VDD ring;
#   - VSS over 41-77 um, from 162 um on the vss rail (160-178 um; 5.5 um clear
#     of IOPadVdd's TopMetal2 pin) across the VDD ring to the inner, VSS ring.
# TopMetal2 is free above 132.5 um in every sg13g2_io pad cell (IOPadVdd: its
# vdd pin up to 156.5 um), from the LEF's pin and OBS shapes. Each strap is
# split around other nets' TopMetal2 (the core grid's stripes running into the
# ring), kept 5 um away (TopMetal2 wide-line spacing). Errors if a strip would
# overlap another net's special wiring or ends without a via at either end.
proc pdn_strap_ns_pads {} {
    set block [ord::get_db_block]
    set tech  [ord::get_db_tech]
    set dbu   [$tech getDbUnitsPerMicron]
    set die   [$block getDieArea]
    set midY  [expr {([$die yMin] + [$die yMax]) / 2}]
    set tm2   [$tech findLayer TopMetal2]
    set um    [list apply {{dbu v} { expr {round($v * $dbu)} }} $dbu]

    set swire(VDD) [odb::dbSWire_create [$block findNet VDD] ROUTED]
    set swire(VSS) [odb::dbSWire_create [$block findNet VSS] ROUTED]
    set shapes [pdn_margin_shapes]
    set space [{*}$um 5.0]
    set minW  [{*}$um 3.0]
    # per net: x-band in the cell, rail (y from the outer edge), strap start
    set spec(VDD) {3 36 140 158 140}
    set spec(VSS) {41 77 160 178 162}
    set cells 0
    set strips [dict create VDD 0 VSS 0]
    set nv 0
    set problems {}
    foreach inst [$block getInsts] {
        set master [[$inst getMaster] getName]
        if { ![string match sg13g2_IOPad* $master] } { continue }
        set bb [$inst getBBox]
        # north/south pads only: 80 um wide, 180 um deep in y
        if { [$bb xMax] - [$bb xMin] != [{*}$um 80] || [$bb yMax] - [$bb yMin] != [{*}$um 180] } { continue }
        set side [expr {[$bb yMin] < $midY ? "S" : "N"}]
        incr cells
        foreach net {VDD VSS} {
            lassign $spec($net) bx0 bx1 r0 r1 from
            set pinOnly [expr {$net eq "VDD" && $master eq "sg13g2_IOPadVdd"}]
            if { $pinOnly } { set from 141.5 }
            lassign [pdn_ring_segment $net $side] rx0 ry0 rx1 ry1
            # die y of a distance from the cell's outer edge
            if { $side eq "S" } {
                set y0 [expr {[$bb yMin] + [{*}$um $from]}]
                set y1 $ry1
                set rl0 [expr {[$bb yMin] + [{*}$um $r0]}]
                set rl1 [expr {[$bb yMin] + [{*}$um $r1]}]
            } else {
                set y0 $ry0
                set y1 [expr {[$bb yMax] - [{*}$um $from]}]
                set rl0 [expr {[$bb yMax] - [{*}$um $r1]}]
                set rl1 [expr {[$bb yMax] - [{*}$um $r0]}]
            }
            set cx0 [expr {[$bb xMin] + [{*}$um $bx0]}]
            set cx1 [expr {[$bb xMin] + [{*}$um $bx1]}]

            # Free x-intervals: the band minus other nets' TopMetal2 across the
            # strap's y-span, grown by the spacing
            set blocked {}
            foreach sh $shapes {
                lassign $sh n l sx0 sy0 sx1 sy1
                if { $n eq $net || $l ne "TopMetal2" } { continue }
                if { $sy0 >= $y1 + $space || $sy1 <= $y0 - $space || $sx1 + $space <= $cx0 || $sx0 - $space >= $cx1 } { continue }
                lappend blocked [list [expr {$sx0 - $space}] [expr {$sx1 + $space}]]
            }
            set free {}
            set x $cx0
            foreach blk [lsort -integer -index 0 $blocked] {
                lassign $blk b0 b1
                if { $b0 - $x >= $minW } { lappend free [list $x $b0] }
                if { $b1 > $x } { set x $b1 }
            }
            if { $cx1 - $x >= $minW } { lappend free [list $x $cx1] }
            if { $free eq {} } { lappend problems "[$inst getName] $net: no room for a TopMetal2 strap"; continue }

            foreach f $free {
                lassign $f x0 x1
                set hit [pdn_overlaps_other_nets $shapes $net TopMetal2 [list $x0 $y0 $x1 $y1]]
                if { $hit eq "" } { set hit [pdn_overlaps_other_nets $shapes $net TopVia2 [list $x0 $y0 $x1 $y1]] }
                if { $hit ne "" } { lappend problems "[$inst getName] $net TopMetal2 strap overlaps $hit"; continue }
                odb::dbSBox_create $swire($net) $tm2 $x0 $y0 $x1 $y1 STRIPE
                dict incr strips $net
                # TopVia2 to the ring segment
                lassign [pdn_via_array $swire($net) $net $x0 [expr {max($y0, $ry0)}] $x1 [expr {min($y1, $ry1)}] $shapes] own existing
                incr nv $own
                if { !$own && !$existing } { lappend problems "[$inst getName] $net strip at x [expr {$x0 / double($dbu)}] has no via to the ring" }
                # TopVia2 to the cell's rail
                if { !$pinOnly } {
                    lassign [pdn_via_array $swire($net) $net $x0 [expr {max($y0, $rl0)}] $x1 [expr {min($y1, $rl1)}] $shapes] own existing
                    incr nv $own
                    if { !$own } { lappend problems "[$inst getName] $net strip at x [expr {$x0 / double($dbu)}] has no via to the $net rail" }
                }
            }
        }
    }
    utl::report "North/south pad straps: $cells pads, VDD [dict get $strips VDD] strips, VSS [dict get $strips VSS] strips (TopMetal2 + TopVia2 at both ends, $nv new TopVia2)"
    if { $problems ne {} } {
        foreach p $problems { utl::report "  $p" }
        error "North/south pad straps: [llength $problems] problems"
    }
}

proc pdn_pad_ring_straps { net } {
    set block [ord::get_db_block]
    set dbnet [$block findNet $net]
    if { $dbnet eq "NULL" } { error "pad ring check: net $net not found" }

    # A strap into the pad ring: a wire of the net that crosses the inner
    # edge of the IO cells, i.e. reaches from outside the outermost padMargin
    # of the die into it. A wire wholly inside that band (the TopMetal1 box
    # over a strap's via array on a pad rail) is not a strap of its own.
    global padMargin
    set die  [$block getDieArea]
    set band [expr {round($padMargin * [[[ord::get_db] getTech] getDbUnitsPerMicron])}]
    set count [dict create W 0 E 0 S 0 N 0]
    foreach swire [$dbnet getSWires] {
        foreach w [$swire getWires] {
            if { [$w isVia] } { continue }
            if { [$w xMin] < [$die xMin] + $band } {
                if { [$w xMax] > [$die xMin] + $band } { dict incr count W }
            } elseif { [$w xMax] > [$die xMax] - $band } {
                if { [$w xMin] < [$die xMax] - $band } { dict incr count E }
            } elseif { [$w yMin] < [$die yMin] + $band } {
                if { [$w yMax] > [$die yMin] + $band } { dict incr count S }
            } elseif { [$w yMax] > [$die yMax] - $band } {
                if { [$w yMin] < [$die yMax] - $band } { dict incr count N }
            }
        }
    }
    return $count
}

proc pdn_check_core_pads {} {
    set block [ord::get_db_block]
    set failed {}

    # Core supply pads on the chip's nets
    set pads 0
    set offnet {}
    foreach inst [$block getInsts] {
        set master [[$inst getMaster] getName]
        if { $master ni {sg13g2_IOPadVdd sg13g2_IOPadVss} } { continue }
        incr pads
        foreach {pin net} {vdd VDD vss VSS} {
            set iterm [$inst findITerm $pin]
            set on [expr {$iterm eq "NULL" || [$iterm getNet] eq "NULL" ? "-" : [[$iterm getNet] getName]}]
            if { $on ne $net } { lappend offnet "[$inst getName]/$pin on $on" }
        }
    }
    utl::report "Core supply pads: $pads, supply pins off VDD/VSS: [llength $offnet]"
    foreach o $offnet { utl::report "  $o" }
    if { $pads == 0 } { lappend failed "no core supply pads" }
    if { $offnet ne {} } { lappend failed "pad supply pins off VDD/VSS" }

    # Every pad-ring cell's IO supply pins on VDDIO/VSSIO (joined by abutment;
    # no grid of their own, so check_power_grid has nothing to check there)
    set ioOff 0
    set ioPins 0
    foreach inst [$block getInsts] {
        if { ![string match sg13g2_* [[$inst getMaster] getName]] } { continue }
        foreach {pin net} {iovdd VDDIO iovss VSSIO} {
            set iterm [$inst findITerm $pin]
            if { $iterm eq "NULL" } { continue }
            incr ioPins
            if { [$iterm getNet] eq "NULL" || [[$iterm getNet] getName] ne $net } { incr ioOff }
        }
    }
    utl::report "Pad ring IO supply pins: $ioPins, off VDDIO/VSSIO: $ioOff"
    if { $ioOff } { lappend failed "pad IO supply pins off VDDIO/VSSIO" }

    # Straps from the core ring into the pad ring
    foreach net {VDD VSS} {
        set c [pdn_pad_ring_straps $net]
        set total [tcl::mathop::+ {*}[dict values $c]]
        utl::report "Core ring straps into the pad ring $net: $total (west [dict get $c W], east [dict get $c E], south [dict get $c S], north [dict get $c N])"
        if { $total == 0 } { lappend failed "no $net straps into the pad ring" }
    }

    if { $failed ne {} } {
        error "Core ring not connected to the pad ring: [join $failed {; }]"
    }
}
