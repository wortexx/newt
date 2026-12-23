# Copyright 2023 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

# Authors:
# - Tobias Senti <tsenti@ethz.ch>
# - Jannis Schönleber <janniss@iis.ee.ethz.ch>
# - Philippe Sauter   <phsauter@ethz.ch>

# Initialize the PDK

utl::report "Init tech from Github PDK"

set dlyline_dir   ${pdk_dir}/../src/mc_delay
set pdk_cells_lib ${pdk_dir}/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib
set pdk_cells_lef ${pdk_dir}/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_stdcell/lef
set pdk_sram_lib  ${pdk_dir}/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/lib
set pdk_sram_lef  ${pdk_dir}/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/lef
# IHP's public IO library (committed views, change public-io-ring design D3)
# and croc's bonding pad (design D4)
set pdk_io_lib    ${pdk_dir}/sg13g2_io/lib
set pdk_io_lef    ${pdk_dir}/sg13g2_io/lef
set pdk_pad_lef   ${pdk_dir}/bondpad/lef

# LIB
# The slow corner is loaded only when the caller sets pnr_signoff_corners to 1
# (the final stage's post-route timing report, change
# refocus-on-fabricable-chip design D4). No repair or report command names a
# corner, so a third corner everywhere would change what every stage repairs.
# tt stays the first corner either way.
if { ![info exists pnr_signoff_corners] } { set pnr_signoff_corners 0 }
if { $pnr_signoff_corners } {
    define_corners tt ff slow
} else {
    define_corners tt ff
}
proc init_tech_read_slow {lib} {
    global pnr_signoff_corners
    if { $pnr_signoff_corners } { read_liberty -corner slow $lib }
}

puts "Init standard cells"
read_liberty -corner tt ${pdk_cells_lib}/sg13g2_stdcell_typ_1p20V_25C.lib
read_liberty -corner ff ${pdk_cells_lib}/sg13g2_stdcell_fast_1p32V_m40C.lib
init_tech_read_slow ${pdk_cells_lib}/sg13g2_stdcell_slow_1p08V_125C.lib

puts "Init IO cells"
# sg13g2_io has no 3.3 V fast corner; ff takes the 3.6 V one, as croc does
read_liberty -corner tt ${pdk_io_lib}/sg13g2_io_typ_1p2V_3p3V_25C.lib
read_liberty -corner ff ${pdk_io_lib}/sg13g2_io_fast_1p32V_3p6V_m40C.lib
# The pinned sg13g2_io views have no slow corner: slow takes the typical one,
# which makes setup through the pads optimistic (docs/tapeout.md).
if { $pnr_signoff_corners } {
    utl::report "Slow corner: sg13g2_io has no slow view, using sg13g2_io_typ_1p2V_3p3V_25C.lib"
}
init_tech_read_slow ${pdk_io_lib}/sg13g2_io_typ_1p2V_3p3V_25C.lib

puts "Init SRAM macros"
# Read Patched SRAMs TODO: add proper corners when released!
read_liberty -corner tt ${pdk_sram_lib}/RM_IHPSG13_1P_64x64_c2_bm_bist_typ_1p20V_25C.lib
read_liberty -corner ff ${pdk_sram_lib}/RM_IHPSG13_1P_64x64_c2_bm_bist_fast_1p32V_m55C.lib
init_tech_read_slow ${pdk_sram_lib}/RM_IHPSG13_1P_64x64_c2_bm_bist_slow_1p08V_125C.lib

read_liberty -corner tt ${pdk_sram_lib}/RM_IHPSG13_1P_256x48_c2_bm_bist_typ_1p20V_25C.lib
read_liberty -corner ff ${pdk_sram_lib}/RM_IHPSG13_1P_256x48_c2_bm_bist_fast_1p32V_m55C.lib
init_tech_read_slow ${pdk_sram_lib}/RM_IHPSG13_1P_256x48_c2_bm_bist_slow_1p08V_125C.lib

read_liberty -corner tt ${pdk_sram_lib}/RM_IHPSG13_1P_256x64_c2_bm_bist_typ_1p20V_25C.lib
read_liberty -corner ff ${pdk_sram_lib}/RM_IHPSG13_1P_256x64_c2_bm_bist_fast_1p32V_m55C.lib
init_tech_read_slow ${pdk_sram_lib}/RM_IHPSG13_1P_256x64_c2_bm_bist_slow_1p08V_125C.lib

read_liberty -corner tt ${pdk_sram_lib}/RM_IHPSG13_1P_512x64_c2_bm_bist_typ_1p20V_25C.lib
read_liberty -corner ff ${pdk_sram_lib}/RM_IHPSG13_1P_512x64_c2_bm_bist_fast_1p32V_m55C.lib
init_tech_read_slow ${pdk_sram_lib}/RM_IHPSG13_1P_512x64_c2_bm_bist_slow_1p08V_125C.lib

read_liberty -corner tt ${pdk_sram_lib}/RM_IHPSG13_1P_1024x64_c2_bm_bist_typ_1p20V_25C.lib
read_liberty -corner ff ${pdk_sram_lib}/RM_IHPSG13_1P_1024x64_c2_bm_bist_fast_1p32V_m55C.lib
init_tech_read_slow ${pdk_sram_lib}/RM_IHPSG13_1P_1024x64_c2_bm_bist_slow_1p08V_125C.lib

read_liberty -corner tt ${pdk_sram_lib}/RM_IHPSG13_1P_2048x64_c2_bm_bist_typ_1p20V_25C.lib
read_liberty -corner ff ${pdk_sram_lib}/RM_IHPSG13_1P_2048x64_c2_bm_bist_fast_1p32V_m55C.lib
init_tech_read_slow ${pdk_sram_lib}/RM_IHPSG13_1P_2048x64_c2_bm_bist_slow_1p08V_125C.lib

puts "Init delay-line macro"
read_liberty -corner tt ${dlyline_dir}/delay_line_D4_O1_6P000.mid_guess.lib
read_liberty -corner ff ${dlyline_dir}/delay_line_D4_O1_6P000.min_guess.lib
init_tech_read_slow ${dlyline_dir}/delay_line_D4_O1_6P000.max.lib

puts "Init tech-lef"
read_lef ${pdk_cells_lef}/sg13g2_tech.lef

puts "Init cell-lef"
read_lef ${pdk_cells_lef}/sg13g2_stdcell.lef
read_lef ${pdk_io_lef}/sg13g2_io.lef
read_lef ${pdk_pad_lef}/bondpad_70x70.lef
read_lef ${pdk_sram_lef}/RM_IHPSG13_1P_64x64_c2_bm_bist.lef
read_lef ${pdk_sram_lef}/RM_IHPSG13_1P_256x48_c2_bm_bist.lef
read_lef ${pdk_sram_lef}/RM_IHPSG13_1P_256x64_c2_bm_bist.lef
read_lef ${pdk_sram_lef}/RM_IHPSG13_1P_512x64_c2_bm_bist.lef
read_lef ${pdk_sram_lef}/RM_IHPSG13_1P_1024x64_c2_bm_bist.lef
read_lef ${pdk_sram_lef}/RM_IHPSG13_1P_2048x64_c2_bm_bist.lef
read_lef ${dlyline_dir}/delay_line_D4_O1_6P000.abst.lef

set ctsBuf [ list sg13g2_buf_16 sg13g2_buf_8 sg13g2_buf_4 sg13g2_buf_2 ]
set ctsBufRoot sg13g2_buf_8

set iocorner     sg13g2_Corner
set iofill       [ list sg13g2_Filler10000 sg13g2_Filler4000 sg13g2_Filler2000 sg13g2_Filler1000 sg13g2_Filler400 sg13g2_Filler200 ]
set iosite       sg13g2_ioSite
set iocornersite sg13g2_cornerSite
set bondPadCell  bondpad_70x70

# the repair_timing/repair_design commands try to use IO cells as buffers...
set dont_use_cells {sg13g2_IOPad*}
