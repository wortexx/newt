# Copyright 2023 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

# Authors:
# - Tobias Senti <tsenti@ethz.ch>
# - Jannis Schönleber <janniss@iis.ee.ethz.ch>
# - Philippe Sauter   <phsauter@ethz.ch>

# Floorplanning stage of the chip
# Macros mostly at the bottom and top with a few on the sides
# aranged to leave a large roughly circular center for logic

utl::report "Floorplan: Ring (4-way cache config)"

##########################################################################
# Mark all macros as unplaced
##########################################################################

set block [ord::get_db_block]
set insts [odb::dbBlock_getInsts $block]
foreach inst $insts {
  odb::dbInst_setPlacementStatus $inst "none"
}

##########################################################################
# RAM size
##########################################################################
set RamMaster64x64    [[ord::get_db] findMaster "RM_IHPSG13_1P_64x64_c2_bm_bist"]
set RamSize64x64_W    [ord::dbu_to_microns [$RamMaster64x64 getWidth]]
set RamSize64x64_H    [ord::dbu_to_microns [$RamMaster64x64 getHeight]]

set RamMaster256x64   [[ord::get_db] findMaster "RM_IHPSG13_1P_256x64_c2_bm_bist"]
set RamSize256x64_W   [ord::dbu_to_microns [$RamMaster256x64 getWidth]]
set RamSize256x64_H   [ord::dbu_to_microns [$RamMaster256x64 getHeight]]

set RamMaster256x48   [[ord::get_db] findMaster "RM_IHPSG13_1P_256x48_c2_bm_bist"]
set RamSize256x48_W   [ord::dbu_to_microns [$RamMaster256x48 getWidth]]
set RamSize256x48_H   [ord::dbu_to_microns [$RamMaster256x48 getHeight]]

set RamMaster512x64   [[ord::get_db] findMaster "RM_IHPSG13_1P_512x64_c2_bm_bist"]
set RamSize512x64_W   [ord::dbu_to_microns [$RamMaster512x64 getWidth]]
set RamSize512x64_H   [ord::dbu_to_microns [$RamMaster512x64 getHeight]]

set RamMaster1024x64  [[ord::get_db] findMaster "RM_IHPSG13_1P_1024x64_c2_bm_bist"]
set RamSize1024x64_W  [ord::dbu_to_microns [$RamMaster1024x64 getWidth]]
set RamSize1024x64_H  [ord::dbu_to_microns [$RamMaster1024x64 getHeight]]

set RamMaster2048x64  [[ord::get_db] findMaster "RM_IHPSG13_1P_2048x64_c2_bm_bist"]
set RamSize2048x64_W  [ord::dbu_to_microns [$RamMaster2048x64 getWidth]]
set RamSize2048x64_H  [ord::dbu_to_microns [$RamMaster2048x64 getHeight]]


##########################################################################
# Chip sizes and margins
##########################################################################
# Taped-out Basilisk die. pnr_die_scale (scripts/pnr/common.tcl, or
# PNR_DIE_SCALE; 1.0 when neither is set) scales the core's width and height,
# so utilization drops by about 1/scale^2. Macros are placed relative to the
# core edges and follow it; pads keep their positions along each edge relative
# to the core (basilisk_io.tcl), which leaves unused pad sites near two corners
# on a larger die (openspec/changes/raise-gpl-density-target design D5).
#
# The core is the invariant (change public-io-ring, design D2): it is the core
# every run before that change had at the same scale, computed with the
# pre-release pad ring's 310 um depth (legacyPadMargin). The die is that core
# plus the sg13g2_io ring: IO cell depth padD plus the bondpad padBond outside
# it, then the power-ring space floorMargin - 60 um less per side than before.
set chipW_tapeout    6230.0
set chipH_tapeout    5478.0
if { [info exists ::env(PNR_DIE_SCALE)] && $::env(PNR_DIE_SCALE) ne "" } {
    set dieScale $::env(PNR_DIE_SCALE)
} elseif { [info exists pnr_die_scale] } {
    set dieScale $pnr_die_scale
} else {
    set dieScale 1.0
}
# thickness of annular ring for pads: sg13g2_io cell depth and pitch width,
# bondpad (bondpad_70x70) outside the cell at the die edge
set padD              180.0
set padW               80.0
set padBond            70.0
set padMargin         [expr {$padD + $padBond}]
# the pre-release pad ring's depth, kept only to reproduce the earlier core
set legacyPadMargin   310.0

# thickness of annular ring for power-ring
set floorMargin        70.0
# extra keepout annular ring inside floor (only applies to macros!)
# large enough for a few standard cells between core-ring and macros
set floorPaddingX       8.0
set floorPaddingY      14.0

set coreMargin        [expr $padMargin + $floorMargin]
set legacyCoreMargin  [expr $legacyPadMargin + $floorMargin]

# Whole microns, so the IO rows stay on the 1 um IO site grid. The core size is
# exactly the earlier flow's (die - 2*legacyCoreMargin), the die follows it.
set coreW [expr {round(($chipW_tapeout - 2*$legacyCoreMargin) * $dieScale)}]
set coreH [expr {round(($chipH_tapeout - 2*$legacyCoreMargin) * $dieScale)}]
set chipW [expr {$coreW + 2*round($coreMargin)}].0
set chipH [expr {$coreH + 2*round($coreMargin)}].0
utl::report "Die: $chipW x $chipH um, pad ring + power ring $coreMargin um per side (core scale $dieScale of the taped-out $chipW_tapeout x $chipH_tapeout)"

# minimum macro-to-macro distance
set macroMargin        10.0
# halo around each macro
set haloBlockL         1.0
set haloBlockR         1.0
set haloBlockB         1.0
set haloBlockT         1.0


##########################################################################
# Chip and Core Area
##########################################################################

utl::report "Rotated Floorplan"
# The core box is the earlier flow's site-snapped core (legacyCoreMargin on the
# legacy die), moved toward the origin by whole sites and rows - about the 60 um
# the pad ring shrank - so it is already on the site grid and keeps its exact
# width, height and row count (public-io-ring design D2). Computed in DBU.
set coreSite ""
foreach lib [[ord::get_db] getLibs] {
    set s [$lib findSite CoreSite]
    if { $s ne "NULL" && $s ne "" } { set coreSite $s }
}
if { $coreSite eq "" } { error "floorplan: site CoreSite not found in the loaded LEFs" }
set dbu      [[[ord::get_db] getTech] getDbUnitsPerMicron]
set siteWdbu [$coreSite getWidth]
set rowHdbu  [$coreSite getHeight]
set legacyMdbu [expr {round($legacyCoreMargin * $dbu)}]
set legacyLLx  [expr {(($legacyMdbu + $siteWdbu - 1) / $siteWdbu) * $siteWdbu}]
set legacyLLy  [expr {(($legacyMdbu + $rowHdbu - 1) / $rowHdbu) * $rowHdbu}]
set nSites     [expr {(($coreW + 2*round($legacyCoreMargin)) * $dbu - $legacyMdbu - $legacyLLx) / $siteWdbu}]
set nRows      [expr {(($coreH + 2*round($legacyCoreMargin)) * $dbu - $legacyMdbu - $legacyLLy) / $rowHdbu}]
set shiftDbu   [expr {round(($legacyCoreMargin - $coreMargin) * $dbu)}]
set coreLLx    [expr {$legacyLLx - round(double($shiftDbu) / $siteWdbu) * $siteWdbu}]
set coreLLy    [expr {$legacyLLy - round(double($shiftDbu) / $rowHdbu) * $rowHdbu}]
set coreURx    [expr {$coreLLx + $nSites * $siteWdbu}]
set coreURy    [expr {$coreLLy + $nRows * $rowHdbu}]
set coreBox    [lmap v [list $coreLLx $coreLLy $coreURx $coreURy] {expr {double($v) / $dbu}}]
utl::report "Core: $coreBox um ($nSites sites x $nRows rows, the earlier core moved by whole sites/rows)"

initialize_floorplan -die_area "0 0 $chipW $chipH" \
                     -core_area $coreBox \
                     -site "CoreSite"

# ToDo: get sites from stdcell lef as union of all regex-matches "^\s*SITE\s+([0-9a-zA-Z_]+)\s*;\s*$"

# core gets snapped to site-grid -> adjust
set coreArea          [ord::get_core_area]
set coreArea_leftX    [lindex $coreArea 0]
set coreArea_bottomY  [lindex $coreArea 1]
set coreArea_rightX   [lindex $coreArea 2]
set coreArea_topY     [lindex $coreArea 3]

set floor_leftX       [expr $coreArea_leftX + $floorPaddingX]
set floor_bottomY     [expr $coreArea_bottomY + $floorPaddingY]
set floor_rightX      [expr $coreArea_rightX - $floorPaddingX]
set floor_topY        [expr $coreArea_topY - $floorPaddingY]
set floor_midpointX   [expr $floor_leftX + ($floor_rightX - $floor_leftX)/2]
set floor_midpointY   [expr $floor_bottomY + ($floor_topY - $floor_bottomY)/2]


##########################################################################
# Tracks 
##########################################################################
utl::report "Metal Tracks"
make_tracks Metal1    -x_offset 0 -x_pitch 0.48 -y_offset 0 -y_pitch 0.42
make_tracks Metal2    -x_offset 0 -x_pitch 0.48 -y_offset 0 -y_pitch 0.42
make_tracks Metal3    -x_offset 0 -x_pitch 0.48 -y_offset 0 -y_pitch 0.42
make_tracks Metal4    -x_offset 0 -x_pitch 0.48 -y_offset 0 -y_pitch 0.42
make_tracks Metal5    -x_offset 0 -x_pitch 0.48 -y_offset 0 -y_pitch 0.42
make_tracks TopMetal1 -x_offset 1.64 -x_pitch 3.28 -y_offset 1.64 -y_pitch 3.28
make_tracks TopMetal2 -x_offset 2.00 -x_pitch 4.00 -y_offset 2.00 -y_pitch 4.00

# useful to align things (eg: standard-cell macros)
set siteHeight        [ord::dbu_to_microns [[dpl::get_row_site] getHeight]]


##########################################################################
# Pads/IOs 
##########################################################################
source src/basilisk_io.tcl


##########################################################################
# Placing macros
##########################################################################
source scripts/floorplan_util.tcl


##########################################################################
# Macro paths
##########################################################################
utl::report "Macro Names"
source scripts/macros_4way.tcl

##########################################################################
# Placing 
##########################################################################
utl::report "Place Macros"
# routing channels between groups of side-by-side macros
set channelX    30.0
set channelXMin 15.0

# routing channels between macros on-top of eachother
set channelY    30.0
set channelYMin 15.0



##########################################################################
# Place axi_llc_data_ways data macro
##########################################################################
# First group placed in top-left corner

# LLC Way-0
set X [expr $floor_leftX]
set Y [expr $floor_topY - $RamSize2048x64_H]
placeInstance $axi_data_0 $X $Y R0
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_data_0

# LLC Way-1
set X [expr $X + $RamSize2048x64_W + $channelXMin]
set Y [expr $floor_topY - $RamSize2048x64_H]
placeInstance $axi_data_1 $X $Y R0
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_data_1

# Second group placed in top-right corner
# LLC Way-3
set X [expr $X + $RamSize2048x64_W + $channelXMin]
set Y [expr $floor_topY - $RamSize2048x64_H]
placeInstance $axi_data_3 $X $Y R0
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_data_3

# LLC Way-2
set X [expr $X + $RamSize2048x64_W + $channelXMin]
set Y [expr $floor_topY - $RamSize2048x64_H]
placeInstance $axi_data_2 $X $Y R0
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_data_2


##########################################################################
# Place axi_llc_hit_miss_unit tag macro
##########################################################################
# Tags go in the top-right

# three horizontal at the top
# axi_hitmiss_tag_2
set X [expr $floor_rightX - $RamSize256x48_H - 1.2*$channelX - $RamSize256x48_W]
set Y [expr $floor_topY - $RamSize256x48_H]
placeInstance $axi_hitmiss_tag_2 $X $Y R0
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_hitmiss_tag_2

# axi_hitmiss_tag_1
set X [expr $X - $channelXMin - $RamSize256x48_W]
set Y [expr $Y]
placeInstance $axi_hitmiss_tag_1 $X $Y R0
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_hitmiss_tag_1

# axi_hitmiss_tag_0
set X [expr $X - $channelXMin - $RamSize256x48_W]
set Y [expr $Y]
placeInstance $axi_hitmiss_tag_0 $X $Y R0
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_hitmiss_tag_0

cut_rows -halo_width_y 1 -halo_width_x 7.5

# one rotated on the right-side
# axi_hitmiss_tag_3
set X [expr $floor_rightX - $RamSize256x48_H]
set Y [expr $floor_topY - $RamSize256x48_W]
placeInstance $axi_hitmiss_tag_3 $X $Y R270
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $axi_hitmiss_tag_3


##########################################################################
# Place cva6_icache_tag
##########################################################################
# L1 Instr tags go on the left side at the bottom, above the I-cache data

# I-Cache way-0 tags
set X [expr $floor_leftX]
set Y [expr $floor_bottomY + 3*$channelY + 3*$RamSize256x64_H + $channelYMin + $RamSize256x64_W]
placeInstance $cva6_icache_tag_0 $X $Y R90
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_tag_0

# I-Cache way-1 tags
set X [expr $X ]
set Y [expr $Y + $RamSize256x48_W + $channelYMin]
placeInstance $cva6_icache_tag_1 $X $Y R90
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_tag_1

# I-Cache way-2 tags
set X [expr $X ]
set Y [expr $Y + $RamSize256x48_W + $channelYMin]
placeInstance $cva6_icache_tag_2 $X $Y R90
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_tag_2

# I-Cache way-3 tags
set X [expr $X ]
set Y [expr $Y + $RamSize256x48_W + $channelYMin]
placeInstance $cva6_icache_tag_3 $X $Y R90
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_tag_3

set dLineY [expr $Y + $RamSize256x48_W + $channelYMin]


##########################################################################
# Place cva6_icache_data
##########################################################################
# L1-Instruction cache goes into the bottom-left corner

# I-Cache way-0 data[127:64]
set X [expr $floor_leftX]
set Y [expr $floor_bottomY + 3*$channelY + 3*$RamSize256x64_H]
placeInstance $cva6_icache_data_0_high $X $Y R90
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_data_0_high

# I-Cache way-1 data[127:64]
set X [expr $floor_leftX ]
set Y [expr $floor_bottomY]
placeInstance $cva6_icache_data_1_high $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_data_1_high

# I-Cache way-2 data[127:64]
set X [expr $X ]
set Y [expr $Y + $RamSize256x64_H + $channelY]
placeInstance $cva6_icache_data_2_high $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_data_2_high

# I-Cache way-3 data[127:64]
set X [expr $X ]
set Y [expr $Y + $RamSize256x64_H + $channelY]
placeInstance $cva6_icache_data_3_high $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_data_3_high

# I-Cache way-0 data[63:0]
set X [expr $X + $RamSize256x64_W + 3.5*$channelX]
set Y [expr $floor_bottomY]
placeInstance $cva6_icache_data_0_low $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $channelX $haloBlockT $cva6_icache_data_0_low

# I-Cache way-1 data[63:0]
set X [expr $X ]
set Y [expr $Y + $RamSize256x64_H + $channelY]
placeInstance $cva6_icache_data_1_low $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_data_1_low

# I-Cache way-2 data[63:0]
set X [expr $X + $RamSize256x64_W + 3*$channelX]
set Y [expr $floor_bottomY]
placeInstance $cva6_icache_data_2_low $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_data_2_low

# I-Cache way-3 data[63:0]
set X [expr $X ]
set Y [expr $Y + $RamSize256x64_H + $channelY]
placeInstance $cva6_icache_data_3_low $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_icache_data_3_low

# add_macro_blockage $macroMargin $cva6_icache_data_1_low $cva6_icache_data_0_high


##########################################################################
# Place cva6_wt_dcache_tag
##########################################################################
# L1 Data tags go on the right side (rotated) at the bottom

# D-Cache way-0 tag
set X [expr $floor_rightX - $RamSize256x48_H]
set Y [expr $floor_bottomY + 2*$channelYMin +2*$RamSize256x64_W]
placeInstance $cva6_wt_dcache_tag_0 $X $Y R270
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_tag_0

# D-Cache way-1 tag
set X [expr $X ]
set Y [expr $Y + $RamSize256x48_W + $channelYMin]
placeInstance $cva6_wt_dcache_tag_1 $X $Y R270
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_tag_1

# D-Cache way-2 tag
set X [expr $X ]
set Y [expr $Y + $RamSize256x48_W + $channelYMin]
placeInstance $cva6_wt_dcache_tag_2 $X $Y R270
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_tag_2

# D-Cache way-3 tag
set X [expr $X ]
set Y [expr $Y + $RamSize256x48_W + $channelYMin]
placeInstance $cva6_wt_dcache_tag_3 $X $Y R270
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_tag_3


###########################################################################
# Place data sram 
########################################################################### 
# L1-Data cache goes at the bottom, next to the I-cache data

# D-Cache way-0 data[63:0]
set X [expr $floor_rightX - $RamSize256x64_H]
set Y [expr $floor_bottomY]
placeInstance $cva6_wt_dcache_data_0_low $X $Y R270
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_0_low

# D-Cache way-0 data[127:64]
set X [expr $X]
set Y [expr $Y + $RamSize256x64_W + $channelYMin]
placeInstance $cva6_wt_dcache_data_0_high $X $Y R270
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_0_high


# D-Cache way-1 data[127:64]
set X [expr $floor_rightX - $RamSize256x64_H - $RamSize256x64_W - 3*$channelX]
set Y [expr $floor_bottomY]
placeInstance $cva6_wt_dcache_data_1_high $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_1_high

# D-Cache way-1 data[63:0]
set X [expr $X]
set Y [expr $Y + $RamSize256x64_H + $channelY]
placeInstance $cva6_wt_dcache_data_1_low $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_1_low


# D-Cache way-2 data[127:64]
set X [expr $X - $RamSize256x64_W - 3*$channelX]
set Y [expr $floor_bottomY]
placeInstance $cva6_wt_dcache_data_2_high $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_2_high

# D-Cache way-2 data[63:0]
set X [expr $X]
set Y [expr $Y + $RamSize256x64_H + $channelY]
placeInstance $cva6_wt_dcache_data_2_low $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_2_low


# D-Cache way-3 data[127:64]
set X [expr $X - $RamSize256x64_W - 3*$channelX]
set Y [expr $floor_bottomY]
placeInstance $cva6_wt_dcache_data_3_high $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_3_high

# D-Cache way-3 data[63:0]
set X [expr $X]
set Y [expr $Y + $RamSize256x64_H + $channelY]
placeInstance $cva6_wt_dcache_data_3_low $X $Y R180
addHaloToBlock $haloBlockL $haloBlockB $haloBlockR $haloBlockT $cva6_wt_dcache_data_3_low

#add_macro_blockage 0 $cva6_wt_dcache_data_1_high $cva6_wt_dcache_data_0_low


# the blockages on-top of the macro blocks do not remove the std-cell rows between them
# when using pdngen, so we cut them manually with an extra X-halo
cut_rows -halo_width_y 1 -halo_width_x 2


##########################################################################
# Place delay lines
##########################################################################
# delay lines after cut since they are essentially multi-row standard cells

if { ![info exists ::env(HYPER_CONF)] || $::env(HYPER_CONF) ne "NO_HYPERBUS"} {
  set dLineMaster  [[ord::get_db] findMaster "delay_line_D4_O1_6P000"]
  set dLineSize_H  [ord::dbu_to_microns [$dLineMaster getHeight]]

  # alternating power rails means it repeats after two site-heights, not one
  set doubleSite [expr 2 * $siteHeight]

  # starting distance from bottom of core in double-sites
  set dLineY_numSites [expr {ceil(($dLineY - $coreArea_bottomY) / $doubleSite)}]
  set dLineY2_numSites [expr {ceil($dLineSize_H / $doubleSite)} + $dLineY_numSites]
  # distance from bottom in microns (steps are multiples of double-sites)
  set dLineY_rounded  [expr $dLineY_numSites * $doubleSite + $coreArea_bottomY]
  set dLineY2_rounded  [expr $dLineY2_numSites * $doubleSite + $coreArea_bottomY]

  # On the rows' site grid too: floor_leftX (core edge + floorPaddingX) is
  # 8 um = 16.67 sites in, and 0.16 um off the grid the macro's tie contacts and
  # Activ clash with the neighbouring cells' (floorplan_util.tcl
  # check_delay_lines_on_grid). Rounding up keeps at least the padding.
  set X [snap_up_to_site_grid $floor_leftX]
  # 785 cell-rows above first (bottom of core-area)
  placeInstance $delay_line_rx $X $dLineY_rounded  R0
  placeInstance $delay_line_tx $X $dLineY2_rounded R0
  check_delay_lines_on_grid
}


##########################################################################
# Keep standard cells out of the macro-to-core margins and macro channels
##########################################################################
# Last step, so every macro (the delay lines included) is placed. See
# block_macro_core_margins and block_macro_channels in floorplan_util.tcl, and
# pnr_macro_margin_max and pnr_macro_channel_max in pnr/common.tcl.
block_macro_core_margins $pnr_macro_margin_max
block_macro_channels $pnr_macro_channel_max $pnr_macro_margin_max
