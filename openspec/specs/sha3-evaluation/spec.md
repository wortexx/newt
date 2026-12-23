# sha3-evaluation Specification

## Purpose

Defines how the SHA-3 instruction extension and its MMIO comparison arm are verified and measured: correctness, cycle counts, area, timing, power, and the ISE/MMIO crossover. The results must be reproducible from the repository and comparable with arXiv:2508.20653's benchmarking method.

## Requirements

### Requirement: Known-answer correctness gate

The project SHALL provide known-answer test programs that hash NIST SHA-3 test-vector messages for SHA3-224, SHA3-256, SHA3-384 and SHA3-512. They SHALL use each implementation under test: the instruction extension, the MMIO accelerator, and each software baseline. Each program SHALL compare every computed digest with the expected value, and SHALL exit non-zero on the first mismatch, naming the variant, implementation and vector. The vector set SHALL include the empty message, at least one message whose length is not a multiple of 8 bytes, and messages exactly at, one byte below and one byte above each variant's rate. A subset of the NIST long-message vectors SHALL also be included, sized so the full set completes on the Xcelium lane within its configured timeout.

#### Scenario: All implementations pass the vectors

- **WHEN** the known-answer programs run on the Xcelium lane against the SoC with the coprocessor and accelerator connected
- **THEN** every program reports `PASS`

#### Scenario: A wrong digest fails loudly

- **WHEN** an implementation produces a digest that differs from the expected value for any vector
- **THEN** the program exits non-zero, its UART log names the variant, implementation and vector index, and the lane reports `FAIL`

### Requirement: Pinned, reproducible software baselines

The software baselines SHALL be the RISC-V reference SHA-3 implementation and the Keccak Team (XKCP) Keccak-p[1600] implementation, vendored at recorded upstream revisions with their licenses. Both SHALL be built with the same compiler, the same compiler version and the same optimization flags as the instruction-extension code. The flags and the target ISA string SHALL be recorded alongside every reported number. The report SHALL state that the target ISA lacks bit-manipulation rotate instructions, and SHALL give the share of baseline instructions spent synthesizing rotates, so that a reader can judge how much of the speedup comes from that absence.

#### Scenario: Baseline provenance is recorded

- **WHEN** a benchmark result table is produced
- **THEN** it lists, for each baseline, the upstream revision, the compiler version, the optimization flags and the `-march` string

### Requirement: Cycle and instruction counts from RTL simulation

Cycle and retired-instruction counts SHALL be measured on the RTL of the SoC, not on an architectural model. They SHALL be read from the `mcycle` and `minstret` counters immediately around the hashing call, with the counter-read overhead measured and subtracted. For each variant and implementation, counts SHALL be measured for at least four message lengths spanning 0 to at least 4 full blocks. Costs SHALL follow a split model: a one-block message (shorter than the rate) costs its measured value, and longer messages follow a linear model `cycles = a + b * blocks` fitted on the measurements with at least two blocks. The fit SHALL be reported with its residuals, and the measured one-block cost with its deviation from the fitted line. Any figure for longer messages, including figures matched to the paper's long inputs, SHALL be labelled as extrapolated from that fit.

#### Scenario: Per-block cost is reported with its fit quality

- **WHEN** the benchmark runs for SHA3-256 on the instruction extension
- **THEN** the results contain the measured cycles and instructions per message length, the fitted `a` and `b`, the largest residual as a percentage of the measured value, and the one-block cost with its deviation from the fitted line

#### Scenario: Extrapolated values are marked

- **WHEN** a speedup is reported for a message length longer than any measured length
- **THEN** that value is explicitly marked as extrapolated in the report

### Requirement: Speedups comparable to the reference paper

The report SHALL give, for each SHA-3 variant and for short and long inputs, the speedup of the instruction extension over each of the two software baselines, in the same form as arXiv:2508.20653 Table I and its averaged 8.02× and 46.31× figures. It SHALL give `shatr`-based and `kperm`-based figures separately. It SHALL state the differences in method: RTL simulation instead of gem5, an ASIC flow instead of FPGA, and CV-X-IF instead of in-pipeline execution.

#### Scenario: Paper-shaped speedup table

- **WHEN** the evaluation report is generated
- **THEN** it contains a table with rows for ISE-with-`shatr`, ISE-with-`kperm`, RISC-V reference baseline and XKCP baseline, columns for short and long inputs per variant, and the speedup ratios against each baseline

### Requirement: Isolated area of each new block

The area of the coprocessor and of the MMIO accelerator SHALL each be reported as its own hierarchical instance in the full-SoC synthesis report. The synthesis keep-hierarchy selectors for both instances SHALL each match exactly one instance. The whole-SoC change in cells, area and flip-flops against the checked-in stock-SoC baseline SHALL also be reported. That change SHALL be reported together with the known ABC mapping-noise band of untouched modules, so that the reported increase is not attributed to the blocks beyond what their own instances show.

#### Scenario: Block area appears as its own line

- **WHEN** the full-SoC synthesis report of the build with both blocks is inspected
- **THEN** the coprocessor and the accelerator each appear as a separate instance with their own cell count, area and flip-flop count

#### Scenario: A selector that matches nothing is a defect

- **WHEN** either keep-hierarchy selector resolves to zero instances in the synthesized design
- **THEN** the measurement is treated as invalid and is not reported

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

### Requirement: Timing and power with a stated measurement stage

Every reported timing or power figure SHALL name the flow stage it was taken from: block synthesis, post-placement, post-CTS or post-global-route. It SHALL also name the operating corner. A figure taken at post-global-route SHALL also state whether post-route timing repair ran before it was taken, and if the repair was attempted but did not complete, why. An achieved clock period or frequency derived from a worst negative slack SHALL name the stage and the repair status of that slack, and SHALL NOT be presented as the SoC's maximum frequency when repair was skipped. Power for the coprocessor and the accelerator SHALL be computed from switching activity recorded while running a hashing workload on that block. Default activity assumptions SHALL NOT be used. Every energy-per-hash or energy-per-byte figure SHALL be derived from such activity-annotated power, combined with measured cycle counts and the stated clock frequency.

#### Scenario: Power figure carries its provenance

- **WHEN** a power or energy number appears in the report
- **THEN** the report states the flow stage, the corner, the workload that produced the activity, and that the activity was annotated rather than defaulted

#### Scenario: Unavailable stage is reported, not substituted silently

- **WHEN** the P&R lane cannot reach a stage that the report intended to quote from
- **THEN** the report names the stage that was actually used and the reason

#### Scenario: Global-route timing carries its repair status

- **WHEN** a WNS, TNS or achieved period taken at post-global-route appears in the report
- **THEN** the report states whether post-route timing repair ran, and the reference and coprocessor figures it compares were both taken with the same repair status

#### Scenario: Repair attempted but not completed

- **WHEN** post-route timing repair was attempted for a run and timed out or failed
- **THEN** the report quotes the post-global-route figure without repair, labels it as such, and names the repair attempt's outcome and its run

### Requirement: Measured ISE-versus-MMIO crossover

The report SHALL determine the message length at which the MMIO accelerator, in both its CPU-driven and DMA-driven modes, becomes faster in cycles than the instruction extension for SHA3-256, or show that no crossover occurs within the measured range. It SHALL obtain the crossover from the per-implementation linear fits. It SHALL support each crossover with at least one measured point on each side, not with extrapolation alone.

#### Scenario: Crossover is bracketed by measurements

- **WHEN** the crossover length for DMA-driven MMIO versus `kperm`-based ISE is reported
- **THEN** the report shows a measured message length below it where the ISE is faster and a measured length above it where the accelerator is faster

#### Scenario: No crossover found

- **WHEN** one implementation is faster at every measured length
- **THEN** the report states that no crossover was observed in the measured range and gives the fitted lengths at which one would occur, if any, labelled as extrapolated

### Requirement: SoC P&R comparison from legal, like-for-like placements

Every SoC place-and-route figure compared between the reference SoC and the SoC with the SHA-3 blocks SHALL come from runs whose placement passed the flow's gated legality check after both `dpl` and `cts`. Both runs SHALL use the same flow revision, the same die size and the same flow inputs. Flow comments may differ, but nothing that changes behaviour. The reference SHALL be the same SoC without the SHA-3 hardware: CV-X-IF disabled, no Keccak instances, and no external AXI subordinate for the accelerator. Its synthesized netlist SHALL match the earlier pre-coprocessor reference within the known ABC mapping-noise band, or the report SHALL state the deviation. The report SHALL name, for both runs:

- the run identifiers;
- the commit;
- the die size;
- that placement was legal;
- the detailed-routing outcome: the router's final violation count and its iteration count, the antenna checker's violating net and pin counts, or that the run produced no routed design.

Figures quoted earlier from placements that failed the legality check SHALL NOT be used as current results. They MAY be kept only when they are labelled as superseded, together with the reason.

#### Scenario: Both sides legal and on the same die

- **WHEN** the SoC P&R section of the report is generated from a reference run and a SHA-3 run
- **THEN** it states for each run that placement was legal after `dpl` and `cts`, and gives the die size, which is the same for both

#### Scenario: An illegal or mismatched run is rejected

- **WHEN** either run lacks a passed legality check after `dpl` or `cts`, or the two runs report different die sizes
- **THEN** the generator does not emit a comparison table and fails with a message naming the run and the missing or mismatched item

#### Scenario: Reference netlist is the pre-coprocessor SoC

- **WHEN** the reference branch is synthesized
- **THEN** its whole-SoC cells, area and flip-flops are compared with the earlier pre-coprocessor reference synthesis, and the difference is reported with the noise band

#### Scenario: Superseded figures are labelled

- **WHEN** the evaluation summary keeps a figure from the earlier illegal-placement runs
- **THEN** that figure is marked as superseded, together with its runs and the reason (overlapping cells), and is not used to derive any current figure such as the achieved period

#### Scenario: Routed outcome is stated for both runs

- **WHEN** the SoC P&R section is generated from two runs that both completed detailed routing
- **THEN** it gives each run's final router violation count, iteration count and antenna net and pin counts, taken from the run's own status, next to the `grt` figures

#### Scenario: A run without a routed design

- **WHEN** one of the two runs produced no routed design
- **THEN** the section says so for that run instead of giving a violation or antenna count, and does not show a count of zero for it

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
