# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Stage 4/10: dpl - design repair, detailed placement + mirror optimization, adapted from
# ../chip.tcl's "DETAILED PLACEMENT" section
# (openspec/changes/ci-pnr-lane/design.md D1).
#
# Loads gpl.tcl's final checkpoint (gpl2). Pad/clock dont-touch and
# dont_use_cells are still active here in chip.tcl's own flow (lifted only
# at the start of cts.tcl), so they're re-applied again.

source [file join [file dirname [info script]] common.tcl]

set err [catch {
    pnr_load ${proj_name}.gpl2

    pnr_set_pad_dont_touch
    set clock_nets [pnr_set_clock_dont_touch]
    pnr_set_dont_use

    # The checkpoint does not carry the wire RC, and repair_design and the
    # stage's timing report both need it.
    set_wire_rc -clock -layer Metal4
    set_wire_rc -signal -layer Metal4

    # Overloaded gates on the final placement (pnr_dpl_repair_margin in
    # common.tcl). Before legalization, which then places the new buffers.
    if { $pnr_dpl_repair_margin ne "off" } {
        utl::report "Repair design, margin $pnr_dpl_repair_margin %"
        estimate_parasitics -placement
        repair_design -verbose -slew_margin $pnr_dpl_repair_margin \
                      -cap_margin $pnr_dpl_repair_margin
    } else {
        utl::report "Repair design: skipped"
    }

    set DPL_ARGS {}

    utl::report "Detailed placement"
    pnr_detailed_placement {*}$DPL_ARGS
    utl::report "Optimize mirroring"
    optimize_mirroring

    utl::report "Estimate parasitics"
    estimate_parasitics -placement
    report_metrics "${proj_name}.dpl"
    # Report only, and before the gated check so the counts exist when it
    # fails (keep-cells-out-of-macro-margins design D3).
    if { [catch { pnr_report_macro_margins } reportErr] } {
        utl::report "Macro margins: not computed ($reportErr)"
    }
    # Gated: an illegal placement fails dpl here, before any checkpoint
    # exists for a later stage or resume to build on (use-diamond-legalizer
    # design D3).
    pnr_check_placement dpl
    save_checkpoint ${proj_name}.dpl
    report_image "${proj_name}.dpl" true true
} errMsg]

if { $err } {
    pnr_status dpl failed $errMsg
    utl::report "ERROR in dpl stage: $errMsg"
    exit 1
} else {
    pnr_status dpl ok
    exit 0
}
