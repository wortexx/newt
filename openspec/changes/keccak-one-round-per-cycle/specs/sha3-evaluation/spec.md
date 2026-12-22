# Spec Delta

## MODIFIED Requirements

### Requirement: Rounds-per-cycle design-space sweep

The coprocessor's `kperm` rounds-per-cycle parameter SHALL be swept over every supported value. For each value, the report SHALL give the standalone block's area, flip-flop count and critical-path delay against the SoC's 11.0 ns system clock constraint, and `kperm`'s latency in cycles. The value used in the full-SoC build SHALL be justified from this sweep by a stated selection rule: the supported value with the smallest standalone block area among those whose critical path leaves at least 20 % slack at 11.0 ns. The report SHALL state the rule and its reason. The report generator SHALL fail when the value built into the SoC differs from the value the rule selects.

#### Scenario: Sweep table

- **WHEN** the sweep completes
- **THEN** the report contains one row per supported rounds-per-cycle value with area, flip-flops, critical-path delay, slack against 11.0 ns and `kperm` cycles, and names the value selected for the SoC build

#### Scenario: Rule and SoC value disagree

- **WHEN** the report is generated and the SoC's configured rounds-per-cycle value is not the one the stated rule selects from the sweep
- **THEN** the generator fails with a message naming both values, and writes no report

#### Scenario: Rule is stated with its reason

- **WHEN** the sweep section names the selected value
- **THEN** it states the selection rule and the slack floor, lists the eligible values, and gives the reason for the rule: placed SoC timing put the multi-round datapath on the critical path, so the selection favours area over `kperm` latency

## ADDED Requirements

### Requirement: SoC-level comparison when the design point changes

When the SoC's rounds-per-cycle value changes, the report SHALL compare SoC P&R with both SHA-3 arms at the earlier and the new value. Both runs SHALL share flow revision, die and flow inputs, and have legal placement after `dpl` and `cts`. Only the rounds-per-cycle value SHALL differ. The comparison SHALL give WNS/TNS, worst-path endpoints, `grt` overflow and wirelength, and the routed outcome, each with stage and corner.

#### Scenario: Both design points on one flow

- **WHEN** the comparison is generated from a run at the earlier value and a run at the new value
- **THEN** it names both runs, their commits and their rounds-per-cycle values, states that placement was legal in both and that the die is the same, and gives the listed metrics side by side with their deltas

#### Scenario: Runs from different flows are rejected

- **WHEN** the two runs report different die sizes, either run lacks a passed legality check, or the runs differ in anything other than the rounds-per-cycle value
- **THEN** the generator does not emit the comparison table and fails with a message naming the run and the mismatched item

#### Scenario: The critical path's location is stated

- **WHEN** the comparison reports WNS for each run
- **THEN** it states for each run whether the worst path lies inside a SHA-3 block or outside both, named by its start and end points

#### Scenario: No improvement is reported as measured

- **WHEN** WNS at the new value is not better than at the earlier value
- **THEN** the report gives the measured figures and delta as they are, and does not attribute the delta to the SHA-3 blocks unless the worst path lies in one of them

### Requirement: Earlier design-point figures are kept and dated

When the SoC's rounds-per-cycle value changes, figures measured at the earlier value from legal runs SHALL be kept in the report, dated and labelled as the earlier design point. They SHALL NOT be labelled superseded, and SHALL NOT be used to derive any current figure.

#### Scenario: Earlier design point stays visible

- **WHEN** the report is regenerated after the design point changed
- **THEN** the earlier value's synthesis, power and P&R figures appear in a dated section naming that value, and the current figures, such as the achieved period, are derived only from runs at the new value
