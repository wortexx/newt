# Copyright 2023 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

# Authors:
# - Tobias Senti <tsenti@ethz.ch>
# - Jannis Schönleber <janniss@iis.ee.ethz.ch>
# - Philippe Sauter <phsauter@ethz.ch>

# Some useful functions for floorplaning

#Add Placement blockage
proc add_macro_blockage {negative_padding name1 name2} {
  set block [ord::get_db_block]
  set inst1 [odb::dbBlock_findInst $block $name1]
  set inst2 [odb::dbBlock_findInst $block $name2]
  set bb1 [odb::dbInst_getBBox $inst1]
  set bb2 [odb::dbInst_getBBox $inst2]
  # Find min max of X and Y
  set minx [expr min( [odb::dbBox_xMin $bb1], [odb::dbBox_xMin $bb2]) + [ord::microns_to_dbu $negative_padding]]
  set miny [expr min( [odb::dbBox_yMin $bb1], [odb::dbBox_yMin $bb2]) + [ord::microns_to_dbu $negative_padding]]
  set maxx [expr max( [odb::dbBox_xMax $bb1], [odb::dbBox_xMax $bb2]) - [ord::microns_to_dbu $negative_padding]]
  set maxy [expr max( [odb::dbBox_yMax $bb1], [odb::dbBox_yMax $bb2]) - [ord::microns_to_dbu $negative_padding]]

  set blockage [odb::dbBlockage_create [ord::get_db_block] $minx $miny $maxx $maxy]
  return $blockage
}

proc create_vert_stripe_blockage {firstX lastX pitchX spacingX width minY maxY} {
  set firstX_dbu [ord::microns_to_dbu $firstX]
  set minY_dbu   [ord::microns_to_dbu $minY]
  set lastX_dbu  [ord::microns_to_dbu $lastX]
  set maxY_dbu   [ord::microns_to_dbu $maxY]
  set pitchx_dbu [ord::microns_to_dbu $pitchX]
  set spacingX_dbu  [ord::microns_to_dbu $spacingX]
  set width_dbu  [ord::microns_to_dbu $width]
  set block      [ord::get_db_block]

  for {set x $firstX_dbu} {$x <= $lastX_dbu} {set x [expr $x + $pitchx_dbu]} {
    set x0 [expr $x - $width_dbu/2]
    set x1 [expr $x + $width_dbu/2]
    puts "stripe blockage: x0:$x0, x1:$x1"
    set blockage [odb::dbBlockage_create $block $x0 $minY_dbu $x1 $maxY_dbu]
    set x0 [expr $x1 + $spacingX_dbu]
    set x1 [expr $x0 + $width_dbu]
    puts "stripe blockage2: x0:$x0, x1:$x1"
    set blockage [odb::dbBlockage_create $block $x0 $minY_dbu $x1 $maxY_dbu]
    
    set $blockage setSoft
  }
}

# place_macro only allows R0, R180, MX, MY -> doesn't work for us
proc placeInstance { name x y orient } {
  puts "placing $name at {$x $y} $orient"

  set block [ord::get_db_block]
  set inst [$block findInst $name]
  if {$inst == "NULL"} {
    error "Cannot find instance $name"
  }

  $inst setLocationOrient $orient
  $inst setLocation [ord::microns_to_dbu $x] [ord::microns_to_dbu $y]
  $inst setPlacementStatus FIRM
}


# Block placement in the gap between each macro and the core edge.
# The floorplans keep macros floorPaddingX/Y off the core edge without cutting
# the rows there, so the placer filled those margins with logic that the macro
# walls in: SRAMs obstruct Metal1-Metal4, so its nets crossed the macro on
# almost nothing or left the core (run 38094932339: 6,308 such cells, 9,313
# nets routed outside the core; docs/infra-plan.md Phase 11). For every BLOCK
# instance, each side whose distance to the matching core edge is in
# (0, max_gap] microns gets a hard placement blockage over that gap, along the
# side's full length. Call it after the last macro is placed. max_gap 0 turns
# it off (openspec/changes/keep-cells-out-of-macro-margins design D1).
#
# Where a macro is within max_gap of two core edges, the square between its
# corner and the core's corner is blocked too: the two side blockages and the
# core edges would otherwise enclose it, and a cell there is walled in on every
# side (run 38359120738 failed cts on one cell in the north-east one).

# Margin boxes for one macro bbox, in dbu: a flat list of side name (W, E, S,
# N, or a corner SW/SE/NW/NE) and box {x0 y0 x1 y1}. Shared with
# pnr_report_macro_margins, so the report counts what is blocked.
proc macro_core_margin_boxes {x0 y0 x1 y1 cx0 cy0 cx1 cy1 max_gap} {
  set gap [dict create W [expr {$x0 - $cx0}] E [expr {$cx1 - $x1}] \
                       S [expr {$y0 - $cy0}] N [expr {$cy1 - $y1}]]
  set ok {}
  dict for {side g} $gap {
    dict set ok $side [expr {$g > 0 && $g <= $max_gap}]
  }
  set boxes {}
  if { [dict get $ok W] } { lappend boxes W  [list $cx0 $y0  $x0  $y1] }
  if { [dict get $ok E] } { lappend boxes E  [list $x1  $y0  $cx1 $y1] }
  if { [dict get $ok S] } { lappend boxes S  [list $x0  $cy0 $x1  $y0] }
  if { [dict get $ok N] } { lappend boxes N  [list $x0  $y1  $x1  $cy1] }
  if { [dict get $ok S] && [dict get $ok W] } { lappend boxes SW [list $cx0 $cy0 $x0  $y0] }
  if { [dict get $ok S] && [dict get $ok E] } { lappend boxes SE [list $x1  $cy0 $cx1 $y0] }
  if { [dict get $ok N] && [dict get $ok W] } { lappend boxes NW [list $cx0 $y1  $x0  $cy1] }
  if { [dict get $ok N] && [dict get $ok E] } { lappend boxes NE [list $x1  $y1  $cx1 $cy1] }
  return $boxes
}

proc block_macro_core_margins {max_gap} {
  if { $max_gap <= 0 } {
    puts "Macro margin blocking: off"
    return 0
  }
  set block   [ord::get_db_block]
  set core    [$block getCoreArea]
  set cx0     [$core xMin]
  set cy0     [$core yMin]
  set cx1     [$core xMax]
  set cy1     [$core yMax]
  set gap_dbu [ord::microns_to_dbu $max_gap]
  set count   0

  foreach inst [$block getInsts] {
    if { [[$inst getMaster] getType] ne "BLOCK" } { continue }
    set bbox [$inst getBBox]
    set x0 [$bbox xMin]
    set y0 [$bbox yMin]
    set x1 [$bbox xMax]
    set y1 [$bbox yMax]
    foreach {side box} [macro_core_margin_boxes $x0 $y0 $x1 $y1 \
                          $cx0 $cy0 $cx1 $cy1 $gap_dbu] {
      odb::dbBlockage_create $block {*}$box
      incr count
      puts [format "Macro margin blocked: %s %s, %.2f x %.2f um" \
              [$inst getName] $side \
              [ord::dbu_to_microns [expr {[lindex $box 2] - [lindex $box 0]}]] \
              [ord::dbu_to_microns [expr {[lindex $box 3] - [lindex $box 1]}]]]
    }
  }
  puts "Macro margin blocking: $count blockages (gap <= $max_gap um)"
  return $count
}

# Channel boxes between facing macros, in dbu: one {x0 y0 x1 y1} for every pair
# of macros (each {x0 y0 x1 y1}) that face each other across a gap of at most
# max_gap, over the length both share. A box that ends within margin_gap of a
# core edge is extended to that edge: the margin blockages only run along the
# macros, so the pocket between a channel's end and the core edge would stay
# open and walled in. Shared with pnr_report_macro_margins, so the report
# counts what is blocked.
proc macro_channel_boxes {macros max_gap cx0 cy0 cx1 cy1 margin_gap} {
  set boxes {}
  foreach a $macros {
    lassign $a ax0 ay0 ax1 ay1
    foreach b $macros {
      lassign $b bx0 by0 bx1 by1
      # b to the right of a, sharing some height
      set gap [expr {$bx0 - $ax1}]
      set lo  [expr {max($ay0, $by0)}]
      set hi  [expr {min($ay1, $by1)}]
      if { $gap > 0 && $gap <= $max_gap && $lo < $hi } {
        if { $lo - $cy0 <= $margin_gap } { set lo $cy0 }
        if { $cy1 - $hi <= $margin_gap } { set hi $cy1 }
        lappend boxes [list $ax1 $lo $bx0 $hi]
      }
      # b above a, sharing some width
      set gap [expr {$by0 - $ay1}]
      set lo  [expr {max($ax0, $bx0)}]
      set hi  [expr {min($ax1, $bx1)}]
      if { $gap > 0 && $gap <= $max_gap && $lo < $hi } {
        if { $lo - $cx0 <= $margin_gap } { set lo $cx0 }
        if { $cx1 - $hi <= $margin_gap } { set hi $cx1 }
        lappend boxes [list $lo $ay1 $hi $by0]
      }
    }
  }
  return $boxes
}

# Block placement in the channels between facing macros, up to max_gap microns
# wide. The nets of a cell between two stacked SRAMs have to cross an SRAM,
# which obstructs Metal1-Metal4, so they all compete for its Metal5: at die
# scale 1.15 (run 52034618586) 65 % of the grt overflow sat over the upper
# row of the bottom-left cache SRAMs. The blockages are hard, because
# legalization ignores soft ones and cts then puts clock buffers there (377 in
# the two channels under that hotspot, run 52000204493). Call it after the
# last macro is placed. max_gap 0 turns it off.
proc block_macro_channels {max_gap margin_gap} {
  if { $max_gap <= 0 } {
    puts "Macro channel blocking: off"
    return 0
  }
  set block  [ord::get_db_block]
  set core   [$block getCoreArea]
  set macros {}
  foreach inst [$block getInsts] {
    if { [[$inst getMaster] getType] ne "BLOCK" } { continue }
    set bbox [$inst getBBox]
    lappend macros [list [$bbox xMin] [$bbox yMin] [$bbox xMax] [$bbox yMax]]
  }
  set count 0
  foreach box [macro_channel_boxes $macros [ord::microns_to_dbu $max_gap] \
                 [$core xMin] [$core yMin] [$core xMax] [$core yMax] \
                 [ord::microns_to_dbu $margin_gap]] {
    odb::dbBlockage_create $block {*}$box
    incr count
    lassign $box x0 y0 x1 y1
    puts [format "Macro channel blocked: (%.2f, %.2f) - (%.2f, %.2f) um" \
            [ord::dbu_to_microns $x0] [ord::dbu_to_microns $y0] \
            [ord::dbu_to_microns $x1] [ord::dbu_to_microns $y1]]
  }
  puts "Macro channel blocking: $count blockages (gap <= $max_gap um)"
  return $count
}

# Site grid of the standard-cell rows, in dbu: {origin site_width}, with the
# origin reduced modulo the site width. Every row and row segment shares it
# (cut_rows splits rows at site boundaries).
proc row_site_grid {} {
  set rows [[ord::get_db_block] getRows]
  if { [llength $rows] == 0 } {
    error "No standard-cell rows to take the site grid from"
  }
  set row [lindex $rows 0]
  set w [[$row getSite] getWidth]
  lassign [$row getOrigin] ox oy
  return [list [expr {$ox % $w}] $w]
}

# x in microns, rounded up to the next site boundary of the rows.
proc snap_up_to_site_grid {x} {
  lassign [row_site_grid] ox w
  set xd [ord::microns_to_dbu $x]
  set n [expr {int(ceil(double($xd - $ox) / $w))}]
  return [ord::dbu_to_microns [expr {$ox + $n * $w}]]
}

# Logs each delay line's position and errors if one's origin is off the rows'
# site grid or not on a row boundary. The macro abuts standard cells like a
# multi-row cell; 0.16 um off the grid, its tie contacts overlap theirs and
# its Activ leaves a 0.16 um gap, failing Cnt.a, Cnt.b and Act.b
# (openspec/changes/snap-delay-lines-and-fill-tm1-gaps design D1).
proc check_delay_lines_on_grid { {master delay_line_D4_O1_6P000} } {
  set block [ord::get_db_block]
  lassign [row_site_grid] ox w
  set row_ys [dict create]
  foreach row [$block getRows] {
    lassign [$row getOrigin] rx ry
    dict set row_ys $ry 1
  }
  set row_x [lindex [[lindex [$block getRows] 0] getOrigin] 0]
  set n 0
  foreach inst [$block getInsts] {
    if { [[$inst getMaster] getName] ne $master } { continue }
    lassign [$inst getLocation] x y
    set pos "x [ord::dbu_to_microns $x] y [ord::dbu_to_microns $y] um"
    utl::report "Delay line [$inst getName] at $pos"
    if { ($x - $ox) % $w != 0 || ![dict exists $row_ys $y] } {
      error "Delay line [$inst getName] at $pos is off the standard-cell grid\
             (sites every [ord::dbu_to_microns $w] um in line with the rows at\
             x [ord::dbu_to_microns $row_x] um, origin on a row boundary)"
    }
    incr n
  }
  utl::report "Delay lines on the site grid: $n"
}

proc addHaloToBlock {left bottom right top name} {
  set block [ord::get_db_block]
  set inst [odb::dbBlock_findInst $block $name]

  set bbox [odb::dbInst_getBBox $inst]
  set minx [odb::dbBox_xMin $bbox]
  set miny [odb::dbBox_yMin $bbox]
  set maxx [odb::dbBox_xMax $bbox]
  set maxy [odb::dbBox_yMax $bbox]

  set minx [expr $minx - [ord::microns_to_dbu $left]]
  set miny [expr $miny - [ord::microns_to_dbu $bottom]]
  set maxx [expr $maxx + [ord::microns_to_dbu $right]]
  set maxy [expr $maxy + [ord::microns_to_dbu $top]]
}
