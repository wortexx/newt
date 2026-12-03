# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Stage 5/10: cts - clock tree synthesis + post-CTS setup repair, adapted
# from ../chip.tcl's "CLOCK TREE SYNTHESIS" section
# (openspec/changes/ci-pnr-lane/design.md D1).
#
# Loads dpl.tcl's checkpoint. Re-derives clock dont-touch only to lift it
# again immediately (`unset_dont_touch`), matching chip.tcl's own order:
# clock nets are protected through placement, then freed right before CTS
# so cell insertion/buffering can touch them. Pad dont-touch and
# dont_use_cells remain active from here through drt.tcl.

source [file join [file dirname [info script]] common.tcl]

set err [catch {
    pnr_load ${proj_name}.dpl

    pnr_set_pad_dont_touch
    set clock_nets [pnr_set_clock_dont_touch]
    pnr_set_dont_use

    unset_dont_touch $clock_nets
    utl::report "Repair clock inverters"
    repair_clock_inverters

    utl::report "Clock Tree Synthesis"
    # -signal added alongside chip.tcl's original -clock re-set (task 2.4
    # real bring-up, RSZ-0089 "Could not find a resistance value for any
    # corner"): chip.tcl's single continuous process already had -signal
    # wire_rc active from its own pre-remove_buffers section and never
    # needed to re-set it here; this fresh per-stage process does, since
    # it's the first thing in this process that runs repair_timing (below,
    # via "Repair setup") and needs a resistance/capacitance model to
    # evaluate buffer max wire length.
    set_wire_rc -clock -layer Metal4
    set_wire_rc -signal -layer Metal4
    # Build 1, 2 or 3 (stabilize-cts-tree-depth design D2): only the
    # clustering exponent differs between builds.
    set cts_cmd [list clock_tree_synthesis -buf_list $ctsBuf -root_buf $ctsBufRoot \
                     -sink_clustering_enable -obstruction_aware \
                     {*}[pnr_cts_exponent_options]]
    # utl::report formats its message, so the list's braces become quotes.
    utl::report "CTS build $pnr_cts_build: [string map {\{ \" \} \"} $cts_cmd]"
    # Without the bondpads' second load on the port nets (pnr_detach_bondpads)
    set bondpads [pnr_detach_bondpads]
    {*}$cts_cmd
    pnr_attach_bondpads $bondpads

    # Each tree's depth, size and span, before anything moves its buffers
    # (stabilize-cts-tree-depth design D1). The report never fails the
    # stage; without it, the build is kept.
    if { [catch { pnr_report_clock_trees } trees] } {
        utl::report "WARNING: clock tree report failed: $trees"
        set trees {}
    }
    # Near-empty levels in the register tree: exit 75 before anything is
    # saved, and run_pnr.sh rebuilds from dpl (design D2, D3).
    if { [pnr_cts_choose_build $trees] eq "rebuild" } {
        exit 75
    }

    # Repair wire length between clock pad and clock-tree root
    utl::report "Repair clock nets"
    repair_clock_nets

    source src/basilisk_postcts.sdc

    # legalize cts cells
    utl::report "Detailed placement"
    pnr_detailed_placement
    utl::report "Estimate parasitics"
    estimate_parasitics -placement

    # repair all setup timing
    report_metrics "${proj_name}.cts_unrepaired"

    utl::report "Repair setup"
    repair_timing -setup -skip_pin_swap -verbose -repair_tns 90
    # place inserted cells
    utl::report "Detailed placement"
    pnr_detailed_placement

    utl::report "Estimate parasitics"
    estimate_parasitics -placement
    report_cts -out_file ${report_dir}/${proj_name}.cts.rpt
    report_metrics "${proj_name}.cts"
    # Gated legality check (use-diamond-legalizer design D3). It used to be
    # caught and logged as a warning, which let 10-13 k overlapping cells
    # through to grt in every run until drt aborted on them (DRT-0218, run
    # 37996272102). Report: basilisk_cts_check_placement.rpt, as before.
    pnr_check_placement cts
    save_checkpoint ${proj_name}.cts
    report_image "${proj_name}.cts" true false true
} errMsg]

if { $err } {
    pnr_status cts failed $errMsg
    utl::report "ERROR in cts stage: $errMsg"
    exit 1
} else {
    pnr_status cts ok
    exit 0
}
