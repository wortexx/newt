# Copyright 2023 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

# Authors:
# - Tobias Senti <tsenti@ethz.ch>
# - Jannis Schönleber <janniss@iis.ee.ethz.ch>
# - Philippe Sauter   <phsauter@ethz.ch>

# Power planning

utl::report "Power Grid"
# ToDo: Check connectivity on left and right power pad cells
source scripts/floorplan_util.tcl

##########################################################################
# Reset
##########################################################################

if {[info exists power_grid_defined]} {
    pdngen -ripup
    pdngen -reset
} else {
    set power_grid_defined 1
}

# depending on the power grid this can be useful to change the direction of
# certain layers so it properly connects everywhere, don't forget to reset
# it at the end of this script!
proc setLayerDirection { name direction } {
    set tech [ord::get_db_tech]
    set layer [odb::dbTech_findLayer $tech $name]
    utl::report $name
    utl::report "Was:"
    utl::report [odb::dbTechLayer_getDirection $layer]
    odb::dbTechLayer_setDirection $layer $direction
    utl::report "Now:"
    utl::report [odb::dbTechLayer_getDirection $layer]
}

# setLayerDirection Metal1 HORIZONTAL


##########################################################################
# Global Connections
##########################################################################

# std cells
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VDD} -power
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VSS} -ground
# pads: sg13g2_io core supply pins (change public-io-ring, design D5)
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {vdd} -power
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {vss} -ground
# the supply bondpads' terminals on the pad ring's abutment nets (croc)
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {.*vdd_RING} -power
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {.*vss_RING} -ground
# rams
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VDDARRAY} -power
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VDDARRAY!} -power
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VDD!} -power
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VSS!} -ground

# pads: sg13g2_io IO supply pins and their abutment-net terminals
add_global_connection -net {VDDIO} -inst_pattern {.*} -pin_pattern {iovdd} -power
add_global_connection -net {VSSIO} -inst_pattern {.*} -pin_pattern {iovss} -ground
add_global_connection -net {VDDIO} -inst_pattern {.*} -pin_pattern {.*iovdd_RING} -power
add_global_connection -net {VSSIO} -inst_pattern {.*} -pin_pattern {.*iovss_RING} -ground

# connection
global_connect

# voltage domains
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
# standard cell grid and rings
define_pdn_grid -name {core_grid} -voltage_domains {CORE}


##########################################################################
#  Settings
##########################################################################

# Verify connections
set verify 0


##########################################################################
##  Power settings
##########################################################################
# Core Power Ring
## Space between pads and core -> used for power ring
set PowRingSpace  70
## Spacing must be larger than min-space of long wires of TopMetal2
set pgcrSpacing 5
## Width must be within constraints for TopMetal2
set pgcrWidth 26
## Offset from Core to power ring
set pgcrOffset [expr ($PowRingSpace - $pgcrSpacing - 2 * $pgcrWidth) / 2]

# TopMetal2 Core Power Grid
set tpg2Width     6; # arbitrary number
set tpg2Pitch   138; # multiple of the x-axis pad-to-pad distance (138u)
set tpg2Spacing  48;  # equally spaced
set tpg2Offset  138; # fit between pins & start after the rotated macros

# Macro Power Rings -> M3 and M2
## Spacing must be larger than pitch of M2/M3
set mprSpacing 0.6
## Width
set mprWidth 2
## Offset from Macro to power ring
set mprOffsetX 2.0
set mprOffsetY 0.6

# macro power grid (stripes on TopMetal1/TopMetal2 depending on orientation)
set mpgWidth 8
set mpgSpacing 5; # min spacing for long TM2 stripes
set mpgOffset 20; # chosen to properly connect to power pads 

##########################################################################
##  SRAM power rings
##########################################################################
proc sram_power { name macro } {
    global mprWidth mprSpacing mprOffsetX mprOffsetY mpgWidth mpgSpacing mpgOffset
    # Not every macro type this proc is called for is actually used by every
    # design config (e.g. this design has zero RM_IHPSG13_1P_64x64/512x64/
    # 1024x64_c2_bm_bist instances) - defining a macro power grid for a
    # macro with no instances still computes a stripe pitch from the
    # macro's bare geometry, which can be smaller than a routing layer's
    # minimum pitch (found via OpenROAD 2c56926's PDN generator: "Pitch
    # 11.36 is too small for TopMetal1, must be at least 26.0" on the
    # 64x64 macro, which OpenROAD's own preceding "No instances found for
    # grid" warning already signals nothing needs powering here). Skip
    # rather than let a stricter pitch check crash flow on an unused macro.
    if {[llength [get_cells -filter "ref_name == $macro"]] == 0} {
        utl::report "Skipping power grid for $macro: no instances of this macro in the design"
        return
    }
    # Macro Grid and Rings
    define_pdn_grid -macro -cells $macro -name ${name}_grid -orient "R0 R180 MY MX" \
        -grid_over_boundary -voltage_domains {CORE} \
        -halo {1 1}

    add_pdn_ring -grid ${name}_grid \
        -layer        {Metal3 Metal4} \
        -widths       "$mprWidth $mprWidth" \
        -spacings     "$mprSpacing $mprSpacing" \
        -core_offsets "$mprOffsetX $mprOffsetY" \
        -add_connect

    set sram  [[ord::get_db] findMaster $macro]
    set sramHeight  [ord::dbu_to_microns [$sram getHeight]]
    set stripe_dist [expr $sramHeight - 2*$mpgOffset - $mpgWidth - $mpgSpacing]
    utl::report "stripe_dist of $macro: $stripe_dist"

    # for the large macros there is enough space for additional stripes
    if {$stripe_dist > 300} {
        set number_of_gaps [expr {floor($stripe_dist / 150)}]
        set stripe_dist [expr {floor( ($stripe_dist - 2*$mpgWidth - $mpgSpacing)/$number_of_gaps )}]
    }

    add_pdn_stripe -grid ${name}_grid -layer {TopMetal1} -width $mpgWidth -spacing $mpgSpacing \
                   -pitch $stripe_dist -offset $mpgOffset -extend_to_core_ring -starts_with POWER

    # Connection of Macro Power Ring to standard-cell rails
    add_pdn_connect -grid ${name}_grid -layers {Metal3 Metal1}
    # Connection of Stripes on Macro to Macro Power Ring
    add_pdn_connect -grid ${name}_grid -layers {TopMetal1 Metal3}
    add_pdn_connect -grid ${name}_grid -layers {TopMetal1 Metal4}
    # Connection of Stripes on Macro to Macro Power Pins
    # add_pdn_connect -grid ${name}_grid -layers {TopMetal1 Metal4}
    # Connection of Stripes on Macro to Core Power Stripes
    add_pdn_connect -grid ${name}_grid -layers {TopMetal2 TopMetal1}
}

proc sram_power_rotated { name macro } {
    global mprWidth mprSpacing mprOffsetX mprOffsetY mpgWidth mpgSpacing mpgOffset
    global floor_leftX floor_rightX coreArea_leftX
    # Same zero-instance guard as sram_power - see its comment for why.
    if {[llength [get_cells -filter "ref_name == $macro"]] == 0} {
        utl::report "Skipping power grid for $macro: no instances of this macro in the design"
        return
    }
    # Macro Grid and Rings
    define_pdn_grid -macro -cells $macro -name ${name}_rot_grid -orient "R90 R270 MXR90" \
        -grid_over_boundary -voltage_domains {CORE} \
        -halo {1 1}

    set sram  [[ord::get_db] findMaster $macro]
    set sramHeight [ord::dbu_to_microns [$sram getHeight]]
    set stripe_dist [expr $sramHeight - 2*$mpgOffset - $mpgWidth - $mpgSpacing]
    utl::report "stripe_dist of $macro: $stripe_dist"

    # for the large macros there is enough space for an additional stripe-pair
    if {$stripe_dist > 180} {
        set stripe_dist [expr $stripe_dist/2]
    }

    # local stripes only for the macro grid
    # add_pdn_stripe -grid ${name}_rot_grid -layer {TopMetal2} -width $mpgWidth -spacing $mpgSpacing \
    #                -pitch $stripe_dist -offset $mpgOffset -extend_to_core_ring -starts_with POWER -snap_to_grid

    # assumption: the macros are on the left and right floor edges
    # assumption: only one size of macro is there (otherwise the stripes might collapse)
    # Todo: better solution (ideally check location and height of all given, then generate)
    # pair of stripes over macro on core grid
    add_pdn_stripe -grid core_grid -layer {TopMetal2} -width $mpgWidth -spacing $mpgSpacing \
                   -pitch $stripe_dist -offset [expr $floor_leftX - $coreArea_leftX + $mpgOffset] -number_of_straps 2 \
                   -extend_to_core_ring -starts_with POWER

    add_pdn_stripe -grid core_grid -layer {TopMetal2} -width $mpgWidth -spacing $mpgSpacing \
                   -pitch $stripe_dist -offset [expr $floor_rightX - $coreArea_leftX - $sramHeight + $mpgOffset] -number_of_straps 2 \
                   -extend_to_core_ring -starts_with POWER

    add_pdn_ring -grid ${name}_rot_grid \
        -layer        {Metal3 Metal4} \
        -widths       "$mprWidth $mprWidth" \
        -spacings     "$mprSpacing $mprSpacing" \
        -core_offsets "$mprOffsetX $mprOffsetY" \
        -add_connect

    # Connection of Macro Power Ring to standard-cell rails
    add_pdn_connect -grid ${name}_rot_grid -layers {Metal3 Metal1}
    # Connection of Stripes on Macro to Macro Power Ring
    add_pdn_connect -grid ${name}_rot_grid -layers {TopMetal2 Metal3}
    add_pdn_connect -grid ${name}_rot_grid -layers {TopMetal2 Metal4}
    # Connection of Stripes on Macro to Macro Power Pins
    # add_pdn_connect -grid ${name}_rot_grid -layers {TopMetal2 Metal4}
}


##########################################################################
##  Core Power
##########################################################################

# M2 - M3 for easy connect to standard cell tracks
# TODO: when using this second ring it messes up the vias in the power-ring
# add_pdn_ring -grid {core_grid} \
#    -layer        {Metal2 Metal3} \
#    -widths       "$pgcrWidth $pgcrWidth" \
#    -spacings     "$pgcrSpacing $pgcrSpacing" \
#    -core_offsets "$pgcrOffset $pgcrOffset" \
#    -add_connect

# Top 1 - Top 2
add_pdn_ring -grid {core_grid} \
   -layer        {TopMetal1 TopMetal2} \
   -widths       "$pgcrWidth $pgcrWidth" \
   -spacings     "$pgcrSpacing $pgcrSpacing" \
   -core_offsets "$pgcrOffset $pgcrOffset" \
   -add_connect
# No -connect_to_pads: its pad straps make pdngen trim the TopMetal2 stripes
# short of the ring. pdn_strap_ns_pads/pdn_strap_side_pads draw the pad straps
# after pdngen instead (scripts/pdn_pad_connections.tcl, change public-io-ring).

# M1 Standardcell Rows (tracks)
add_pdn_stripe -grid {core_grid} -layer {Metal1} -width {0.44} -offset {0} \
               -followpins -extend_to_core_ring

sram_power "sram_64x64"   "RM_IHPSG13_1P_64x64_c2_bm_bist"  
sram_power "sram_256x48"  "RM_IHPSG13_1P_256x48_c2_bm_bist" 
sram_power "sram_256x64"  "RM_IHPSG13_1P_256x64_c2_bm_bist" 
sram_power "sram_512x64"  "RM_IHPSG13_1P_512x64_c2_bm_bist" 
sram_power "sram_1024x64" "RM_IHPSG13_1P_1024x64_c2_bm_bist"
sram_power "sram_2048x64" "RM_IHPSG13_1P_2048x64_c2_bm_bist"

sram_power_rotated "sram_256x48"  "RM_IHPSG13_1P_256x48_c2_bm_bist" 
sram_power_rotated "sram_256x64"  "RM_IHPSG13_1P_256x64_c2_bm_bist" 

# Top power grid
# Top 2 Stripe
add_pdn_stripe -grid {core_grid} -layer {TopMetal2} -width $tpg2Width \
               -pitch $tpg2Pitch -spacing $tpg2Spacing -offset $tpg2Offset \
               -extend_to_core_ring

# Top1 is not possible since it would block vias of the other rail to reach standard cell rails below it

# "The add_pdn_connect command is used to define which layers in the power grid are to be connected together. 
#  During power grid generation, vias will be added for overlapping power nets and overlapping ground nets."
# M1 is declared vertical but tracks still horizontal
# vertical TopMetal2 to below horizonals (M1 has horizontal power tracks)
add_pdn_connect -grid {core_grid} -layers {TopMetal2 Metal1}
# Metal2 carries no PDN shapes anywhere in this grid (the only standard-cell
# rail generation in this file - the -followpins stripe above - is on
# Metal1, not Metal2), so this connect has always been a no-op; OpenROAD
# 2c56926's PDN generator hard-errors on it instead of the older version's
# apparent silent tolerance (PDN-0112 "Cannot find shapes to connect to on
# Metal2" - found via task 2.4's real bring-up). Commented out rather than
# deleted, matching this file's existing convention for connects it doesn't
# use (see the TopMetal2/TopMetal1 line below).
# add_pdn_connect -grid {core_grid} -layers {TopMetal2 Metal2}
# Metal4 shapes do exist in this design - but only inside each macro's own
# grid (the Metal3/Metal4 ring in sram_power/sram_power_rotated's
# add_pdn_ring calls), never in core_grid's own scope; add_pdn_connect only
# looks at shapes within the named grid. Macro-to-core connectivity already
# happens where the per-macro rings and core_grid's stripes physically
# overlap on the shared TopMetal1/TopMetal2 layers (each macro grid already
# connects its own ring down to Metal4 within its own scope). Same
# PDN-0112 "Cannot find shapes to connect to" as the Metal2 case above,
# found the same way (task 2.4 real bring-up); commented out for the same
# reason - this connect had nothing in core_grid to act on.
# add_pdn_connect -grid {core_grid} -layers {TopMetal2 Metal4}
# add_pdn_connect -grid {core_grid} -layers {TopMetal2 TopMetal1}
# Power-ring to standardcell rails
# core_grid has no Metal3 shapes of its own either - its only ring is on
# TopMetal1/TopMetal2 (above); the commented-out Metal2/Metal3 ring near
# the top of this file ("messes up the vias in the power-ring") confirms
# that was already tried and abandoned before this change touched
# anything. Metal3 only exists inside each macro's own grid. Same
# PDN-011x "Cannot find shapes to connect to" pattern as the Metal2/Metal4
# cases above (here: PDN-0113, task 2.4 real bring-up); commented out for
# the same reason.
# add_pdn_connect -grid {core_grid} -layers {Metal3 Metal1}
# Same dead-Metal2-connect reasoning as above.
# add_pdn_connect -grid {core_grid} -layers {Metal3 Metal2}


##########################################################################
##  Generate
##########################################################################

pdngen -failed_via_report ${report_dir}/${proj_name}_pdngen.rpt -dont_add_pins

# The pad ring: straps from every north/south pad's rails and from the west/east
# core supply pads to the core ring, then check
# that the pad ring joined the supply nets and is strapped to the core ring
# (scripts/pdn_pad_connections.tcl, change public-io-ring).
source scripts/pdn_pad_connections.tcl
pdn_strap_ns_pads
pdn_strap_side_pads
pdn_check_core_pads

# The delay lines' Metal1-only supply rails, which pdngen leaves 0.44 um short
# of the core rails (scripts/pdn_delay_line_rails.tcl).
source scripts/pdn_delay_line_rails.tcl
pdn_bridge_delay_line_rails

# Channel-repair straps: the staged flow removes them by default
# (PNR_PDN_REPAIR_CHANNELS, scripts/pnr/common.tcl) behind a connectivity
# gate. chip.tcl does not source common.tcl, so the variable may not exist
# there, and that path keeps them.
source scripts/pdn_repair_straps.tcl
if { ![info exists pnr_pdn_repair_channels] } { set pnr_pdn_repair_channels 1 }
utl::report "PDN channel repair: [expr {$pnr_pdn_repair_channels ? {on} : {off}}]"
if { !$pnr_pdn_repair_channels } { pdn_remove_repair_straps_checked }
if { [catch { pdn_report_repair_straps } reportErr] } {
    utl::report "PDN TopMetal2 straps shorter than the core: not counted ($reportErr)"
}

# Same-net TopMetal1 pads closer than the layer's spacing, which pdngen leaves
# between grids, e.g. over the stacked SRAM columns
# (scripts/pdn_fill_gaps.tcl).
source scripts/pdn_fill_gaps.tcl
pdn_fill_same_net_gaps TopMetal1

# The grid is final: both supply nets must be fully connected.
pdn_check_grid

# setLayerDirection Metal1 VERTICAL

# blockages under TM2 core grid
set first_stripX [expr $tpg2Offset + $coreArea_leftX]
create_vert_stripe_blockage $first_stripX $coreArea_rightX $tpg2Pitch $tpg2Spacing $tpg2Width $coreArea_bottomY $coreArea_topY


##########################################################################
##  Verification
##########################################################################

if { $verify } {
    set_pdnsim_net_voltage -net VDD -voltage 1.2
    set_pdnsim_net_voltage -net VSS -voltage 0
    check_power_grid -net VDD
    check_power_grid -net VSS
}
