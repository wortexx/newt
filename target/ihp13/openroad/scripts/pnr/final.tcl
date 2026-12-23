# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Stage 10/10: final - filler placement + DEF export, adapted from
# ../chip.tcl's tail (openspec/changes/ci-pnr-lane/design.md D1/D4).
#
# Best-effort, same as drt.tcl: this stage's outcome never changes the
# flow's overall exit status. Writes out/${proj_name}.final.def, the
# artifact the ci-pnr-lane specs (ci-pipeline: "P&R lane publishes routing
# outputs") require the workflow to upload.
#
# After the DEF, it writes the post-route timing report (final_timing.tcl):
# setup at the slow corner, hold at the fast corner, from extracted
# parasitics. That needs the slow corner, so this stage loads the tech with
# pnr_signoff_corners = 1. The report is best-effort within the stage: a
# failure there is a `final-timing not-computed` status row, never a lost DEF.

set pnr_signoff_corners 1
source [file join [file dirname [info script]] common.tcl]
source [file join [file dirname [info script]] route_patch.tcl]
source [file join [file dirname [info script]] final_timing.tcl]

set err [catch {
    pnr_load ${proj_name}.drt

    # Checked-in fixes for single router shapes that minimal DRC flags
    # (src/${proj_name}_route_patches.tcl); a stale one only warns.
    pnr_apply_route_patches

    pnr_set_pad_dont_touch
    pnr_set_dont_use

    # Fillers abut the cells, so legalization's cell padding
    # (pnr_cell_pad_sites, drc-clean-pnr design D8) must not apply here.
    set_placement_padding -global -left 0 -right 0
    utl::report "Filler placement"
    filler_placement sg13g2_fill*
    # Same non-fatal treatment as cts.tcl - see its comment for why
    # (DPL-0033, read-only validation, congestion-bound design already
    # known/accepted). This stage is best-effort already (past the grt
    # gate), but a caught, reported violation is more informative than an
    # uncaught one that just marks the whole stage "failed".
    utl::report "Check placement"
    if { [catch { check_placement -report_file_name ${report_dir}/${proj_name}_final_check_placement.rpt } checkErr] } {
        utl::report "WARNING: check_placement reported violations (non-fatal, see ${report_dir}/${proj_name}_final_check_placement.rpt): $checkErr"
    }
    save_checkpoint ${proj_name}.final
    report_image "${proj_name}.final" true true false true
    utl::report "Write DEF"
    file mkdir out
    write_def out/${proj_name}.final.def
} errMsg]

# Post-route timing runs last, after the DEF and the final checkpoint:
# extract_parasitics removes metal patches (e.g. for minimum area) from the
# database, as croc's 05_finishing.tcl warns, so nothing may be written from
# the design after it.
if { !$err } {
    # pnr_load reads only basilisk.sdc; clocks are propagated from CTS on,
    # as cts.tcl does, so the report sees the built clock tree.
    if { [catch { source src/basilisk_postcts.sdc } sdcErr] } {
        set timing "not-computed postcts-sdc-failed:[regsub -all {\s+} $sdcErr { }]"
    } else {
        set timing [pnr_final_timing]
    }
    if { [string match "not-computed*" $timing] } {
        pnr_status final-timing not-computed [string range $timing 13 end]
        utl::report "WARNING: post-route timing not computed: $timing"
    } else {
        pnr_status final-timing ok $timing
        utl::report "Post-route timing: $timing"
    }
}

if { $err } {
    pnr_status final failed $errMsg
    utl::report "ERROR in final stage (best-effort, non-fatal to the flow): $errMsg"
    exit 1
} else {
    pnr_status final ok
    exit 0
}
