# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Post-route timing report for the final stage (pnr-flow "The final stage
# reports post-route timing per corner"; change refocus-on-fabricable-chip
# design D4). Extracts parasitics from the detailed routes with OpenRCX, then
# reports setup at the slow corner and hold at the fast corner:
#   - per corner: WNS and TNS of the whole design;
#   - per path group: the worst slack and its full path.
# The design must have been loaded with pnr_signoff_corners = 1, so the slow
# corner exists.
#
# pnr_final_timing writes ${report_dir}/${proj_name}.final.timing.rpt and
# returns a status detail string. On any failure it returns
# "not-computed <reason>" and writes no slack figure (spec scenario
# "Extraction unavailable"). It never estimates parasitics instead.

proc pnr_final_timing_corner_summary {scene_name min_max} {
    set scene [sta::find_scene $scene_name]
    if { $scene eq "NULL" || $scene eq "" } {
        error "corner $scene_name is not defined"
    }
    set wns [sta::worst_slack_scene $scene $min_max]
    set tns [sta::total_negative_slack_scene_cmd $scene $min_max]
    if { $wns > 0 } { set wns_neg 0.0 } else { set wns_neg $wns }
    return [list [format %.3f [sta::time_sta_ui $wns_neg]] [format %.3f [sta::time_sta_ui $tns]]]
}

proc pnr_final_timing {} {
    global openroad_dir report_dir proj_name
    # Fetched by `make rcx-rules` (run-pnr runs it), not committed.
    set rules ${openroad_dir}/rcx/IHP_rcx_patterns.rules
    set rpt ${report_dir}/${proj_name}.final.timing.rpt
    if { ![file exists $rules] } {
        return "not-computed rules-missing:$rules"
    }
    if { [catch {
        define_process_corner -ext_model_index 0 X
        extract_parasitics -ext_model_file $rules
    } err] } {
        regsub -all {\s+} $err { } err
        return "not-computed extraction-failed:$err"
    }
    if { [catch {
        set setup [pnr_final_timing_corner_summary slow max]
        set hold  [pnr_final_timing_corner_summary ff min]
        set fh [open $rpt w]
        puts $fh "# ${proj_name} final post-route timing"
        puts $fh "# parasitics: OpenRCX extract_parasitics -ext_model_file $rules"
        puts $fh "# setup corner: slow (stdcell/SRAM slow_1p08V_125C, delay line max, sg13g2_io typ - no slow view)"
        puts $fh "# hold corner: ff (fast_1p32V_m40C / m55C, sg13g2_io fast_1p32V_3p6V_m40C)"
        puts $fh "setup slow wns [lindex $setup 0] tns [lindex $setup 1]"
        puts $fh "hold ff wns [lindex $hold 0] tns [lindex $hold 1]"
        close $fh
        report_checks -path_delay max -scenes slow -group_path_count 1 -format slack_only >> $rpt
        report_checks -path_delay max -scenes slow -group_path_count 1 -fields {slew capacitance fanout} >> $rpt
        report_checks -path_delay min -scenes ff -group_path_count 1 -format slack_only >> $rpt
        report_checks -path_delay min -scenes ff -group_path_count 1 -fields {slew capacitance fanout} >> $rpt
    } err] } {
        regsub -all {\s+} $err { } err
        return "not-computed report-failed:$err"
    }
    return "setup_slow_wns=[lindex $setup 0] setup_slow_tns=[lindex $setup 1] hold_ff_wns=[lindex $hold 0] hold_ff_tns=[lindex $hold 1]"
}
