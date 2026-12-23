# Spec Delta

## ADDED Requirements

### Requirement: P&R lane removes the checkpoints it restored

When a P&R run restored a previous run's checkpoints onto the self-hosted runner's disk, the lane SHALL delete that restored copy once the run's jobs have finished, whether the run succeeded, failed or was cancelled. The checkpoints in Blob storage SHALL NOT be affected. Before the flow starts, the lane SHALL log the free space on the file system that holds the flow's working directory.

#### Scenario: Resumed run ends

- **WHEN** a P&R run that resumed from a previous run's checkpoints finishes, whatever its outcome
- **THEN** the runner no longer holds the restored copy of those checkpoints, and the previous run's checkpoints are still in Blob storage

#### Scenario: Repeated resumes do not accumulate

- **WHEN** ten P&R runs, each resuming from a different previous run, have completed one after another
- **THEN** the runner holds no restored checkpoint copy from any of them

#### Scenario: Free space is visible

- **WHEN** a P&R run starts its flow
- **THEN** its log states the free space on the file system holding the working directory

## MODIFIED Requirements

### Requirement: P&R lane runs weekly, on demand, and on tags — never per-PR

The system SHALL provide a P&R CI lane, in a workflow separate from the fast and synth lanes, that runs on: a weekly schedule against `main`, a manual `workflow_dispatch`, and pushed tags whose name starts with `tapeout-`, the tapeout-candidate releases (`tapeout-readiness`). A push of any other tag SHALL NOT run it. It SHALL NOT run on pushes or pull requests (labeled or otherwise), so no fork-sourced code can ever reach it via a PR event.

The manual dispatch SHALL accept these optional inputs, all empty by default:

- a previous run whose checkpoints to restore before the flow starts;
- a list of checkpoints to leave out of that restore, so their stages run again;
- a stage after which the run stops;
- the global-placement starting density, the global-placement resize threshold, and the die scale;
- the legalizer used by detailed placement and CTS, and its search window;
- whether to skip post-route timing repair.
- detailed routing's iteration budget;
- which antenna repair runs before detailed routing: jumper insertion only, full repair, or none;
- the share of Metal2's capacity that global routing holds back;
- the share of Metal5's capacity that global routing holds back over the SRAMs;
- the extra share of Metal5's capacity that global routing holds back at the SRAMs' ends;
- whether the power grid keeps the generator's channel-repair straps;
- the placement padding, in sites, on each side of every standard cell.

An empty input SHALL keep the flow's default for that setting. Post-route timing repair SHALL be skipped by default and SHALL run only when the dispatch explicitly asks for it. Antenna repair SHALL run in jumper-only mode by default. Full repair SHALL run only when the dispatch explicitly asks for it, and the dispatch SHALL be able to skip antenna repair. An antenna-repair value that names no known mode SHALL fail the run before P&R starts, rather than fall back to a default. An empty iteration budget SHALL keep the lane's default budget. An empty Metal2 hold-back SHALL keep the flow's default. An empty SRAM Metal5 hold-back SHALL keep the flow's default. An empty SRAM-end Metal5 hold-back SHALL keep the flow's default. An empty channel-repair input SHALL keep the flow's default. An empty cell padding SHALL keep the flow's default of no padding. With all inputs empty, a dispatched run SHALL behave exactly like a scheduled run. These inputs SHALL NOT change the flow's success gate: a run that stops before the gate stage is reached SHALL still exit non-zero, and post-route repair, antenna repair and detailed routing SHALL stay best-effort whether they are skipped, complete, fail or time out. Selecting a legalizer SHALL NOT bypass the flow's placement legality checks.

#### Scenario: Weekly run

- **WHEN** the weekly scheduled trigger fires
- **THEN** the P&R lane runs once against the current `main`

#### Scenario: Tag push

- **WHEN** a tag named `tapeout-<n>` is pushed
- **THEN** the P&R lane runs against that tag

#### Scenario: Other tag push

- **WHEN** a tag whose name does not start with `tapeout-` is pushed, for example `thesis-final`
- **THEN** the P&R lane does not run

#### Scenario: Ordinary PR or push

- **WHEN** a pull request is opened/labeled or a branch is pushed
- **THEN** the P&R lane does not run

#### Scenario: Manual dispatch with no inputs

- **WHEN** a user dispatches the P&R lane without setting any input
- **THEN** the lane runs the full flow from synthesis through detailed route exactly as a scheduled run would, with the default legalizer, with post-route timing repair skipped, and with jumper-only antenna repair before detailed routing

#### Scenario: Manual dispatch re-runs one slice of the flow

- **WHEN** a user dispatches the P&R lane naming a previous run to resume from, a checkpoint to exclude, and a stage to stop after
- **THEN** the lane restores that run's checkpoints (refusing if they were built from a different netlist than the dispatched ref produces), skips every stage whose checkpoint was restored, runs the excluded stage again, stops once the named stage completes, publishes reports and checkpoints as usual, and exits 0 if and only if every stage through the gate was completed or restored

#### Scenario: Manual dispatch selects the legalizer

- **WHEN** a user dispatches the P&R lane naming the non-default legalizer
- **THEN** detailed placement and CTS legalize with it, the placement report names it, and an illegal placement still fails the stage it occurs in

#### Scenario: Manual dispatch widens the legalizer's search window

- **WHEN** a user dispatches the P&R lane with a legalizer search window
- **THEN** every legalization uses that window, the stage logs record the window used, and an illegal placement still fails the stage it occurs in

#### Scenario: Manual dispatch runs post-route repair

- **WHEN** a user dispatches the P&R lane asking for post-route timing repair not to be skipped
- **THEN** the post-route repair stage runs its bounded repair instead of re-saving the global-route checkpoint, its reports are published like any other stage's, and its failure or timeout is recorded in the run's status without changing the run's exit status

#### Scenario: Manual dispatch sets the detailed-routing budget

- **WHEN** a user dispatches the P&R lane with a detailed-routing iteration budget
- **THEN** detailed routing stops after at most that many iterations, the stage's status records the budget used, and the run's exit status still follows the global-route gate

#### Scenario: Manual dispatch runs antenna repair

- **WHEN** a user dispatches the P&R lane asking for full antenna repair
- **THEN** the detailed-route stage runs antenna repair, inserting jumpers and diodes, before routing, its status records that full repair ran, and a failure or timeout in it does not change the run's exit status

#### Scenario: Manual dispatch runs jumper-only antenna repair

- **WHEN** a user dispatches the P&R lane asking for jumper-only antenna repair
- **THEN** the detailed-route stage runs antenna repair before routing without inserting diode cells, its status records that jumper-only repair ran, and a failure or timeout in it does not change the run's exit status

#### Scenario: Manual dispatch skips antenna repair

- **WHEN** a user dispatches the P&R lane asking for no antenna repair
- **THEN** the detailed-route stage routes without running antenna repair, and its status records that repair was skipped

#### Scenario: Manual dispatch names an unknown antenna-repair mode

- **WHEN** a user dispatches the P&R lane with an antenna-repair value that is neither empty nor a known mode
- **THEN** the run fails before P&R starts, with an error listing the accepted values

#### Scenario: Manual dispatch sets global routing's Metal2 hold-back

- **WHEN** a user dispatches the P&R lane with a Metal2 hold-back for global routing
- **THEN** global routing and every later routing stage hold back that share of Metal2's capacity, the stage logs record the value used, Metal3 keeps the flow's default, and the run's exit status still follows the global-route gate

#### Scenario: Manual dispatch sets the SRAM Metal5 hold-back

- **WHEN** a user dispatches the P&R lane with an SRAM Metal5 hold-back
- **THEN** global routing and every later routing stage hold back that share of Metal5's capacity inside every SRAM's footprint, the stage logs record the value used, no other layer's adjustment changes, and the run's exit status still follows the global-route gate

#### Scenario: Manual dispatch pads standard cells

- **WHEN** a user dispatches the P&R lane with a cell padding of N sites
- **THEN** global placement and every legalization keep N free sites on each side of every standard cell, the stage logs record N, the gated legality checks after `dpl` and `cts` fail the stage on any padding violation, filler placement is not padded, and the run's exit status still follows the global-route gate

#### Scenario: Manual dispatch sets the SRAM-end Metal5 hold-back

- **WHEN** a user dispatches the P&R lane with an SRAM-end Metal5 hold-back
- **THEN** global routing and every later routing stage hold back that further share of Metal5's capacity in the end strips of every SRAM, the stage logs record the value used, no other layer's adjustment changes, and the run's exit status still follows the global-route gate

#### Scenario: Manual dispatch turns channel repair off

- **WHEN** a user dispatches the P&R lane with the power-grid generator's channel repair off
- **THEN** the floorplan removes the channel-repair straps after generating the power grid, fails if the removal leaves any supply shape unconnected that was connected before, its log records that the straps were removed, and the run's exit status still follows the global-route gate

### Requirement: A stub job graduates to gating only via an explicit follow-up

Once the blocker a stub job names is resolved (coprocessor RTL exists and passes its own tests, or the Verilator green light passes), the system SHALL require that job to actually evaluate its real condition and fail on a real regression, and SHALL require it be added to `main`'s required status checks at that point — not automatically, but as a deliberate follow-up change.

For the coprocessor checks, the graduating change SHALL define their real conditions as follows. `sim-unit` SHALL run the unit testbenches of every block under `hw/coproc/` in an open-source simulator, and SHALL fail if any testbench reports a mismatch against its reference model or does not complete. `synth-coproc` SHALL synthesize every block under `hw/coproc/` on its own against the project's IHP SG13G2 cell library. It SHALL fail if synthesis errors, if the final synthesis `CHECK` report lists one or more problems, or if any of the flow's `check` passes reports a structural problem (a logic loop, conflicting drivers, or a used-but-undriven wire). The final report alone does not suffice: later passes resolve such structures before it runs. Neither job SHALL depend on the self-hosted runner or on a licensed simulator.

For the SoC check, `sim-soc` SHALL build the Verilator SoC model with the SoC's own CVA6 configuration applied, together with the test programs it runs, from the PR's own sources. It SHALL then run at least the platform boot program (`helloworld.spm.elf`) and one SHA-3 known-answer program that executes the CV-X-IF coprocessor instructions (`sha3_smoke.spm.elf`). It SHALL fail if the model or a program fails to build, if any program reports a failing exit code, if any run exceeds its simulation timeout, or if a run cannot start, for example because a program binary is missing. A failure of the model build or of a simulation run SHALL NOT be retried; only the network dependency checkout MAY be retried. `sim-soc` SHALL run on a GitHub-hosted runner, without the self-hosted VM or a licensed simulator.

#### Scenario: Verilator green light starts passing

- **WHEN** the `verilator-sim-flow` blocker is resolved and `make ig-sim-verilator` passes on the green-light test
- **THEN** a follow-up change updates `sim-soc` to fail on a real regression and adds it to the required-status-checks list

#### Scenario: Coprocessor RTL lands and sim-unit graduates

- **WHEN** the change that adds the Keccak coprocessor RTL under `hw/coproc/` merges
- **THEN** `sim-unit` runs those blocks' unit testbenches, fails the PR on any reference-model mismatch, and appears in `main`'s required status checks

#### Scenario: Coprocessor RTL lands and synth-coproc graduates

- **WHEN** a pull request changes a block under `hw/coproc/` so that its standalone synthesis reports a `CHECK` problem, for example a combinational loop that yosys `check` warns about during synthesis
- **THEN** `synth-coproc` fails, and because it is a required status check the PR cannot merge

#### Scenario: Graduated coprocessor jobs stay on hosted runners

- **WHEN** the graduated `sim-unit` or `synth-coproc` job runs
- **THEN** it runs on a GitHub-hosted runner and does not start or wait for the self-hosted VM

#### Scenario: SoC boot regression fails sim-soc

- **WHEN** a pull request changes the SoC, its configuration or the Verilator harness so that `helloworld.spm.elf` no longer prints its output and exits 0 in the Verilator model
- **THEN** `sim-soc` fails, and because it is a required status check the PR cannot merge

#### Scenario: Coprocessor integration regression fails sim-soc

- **WHEN** a pull request breaks the CV-X-IF path between CVA6 and the Keccak coprocessor so that `sha3_smoke.spm.elf` reports a digest mismatch or hangs
- **THEN** `sim-soc` fails with that program's output and exit status visible in the job log

#### Scenario: Missing test program is a failure, not a retry

- **WHEN** a `sim-soc` run cannot start because its program binary or the model is missing or fails to build
- **THEN** the job fails on the first occurrence without rebuilding or retrying, and its log names the failing step rather than any former blocker

#### Scenario: Graduated sim-soc stays on a hosted runner

- **WHEN** the graduated `sim-soc` job runs
- **THEN** it runs on a GitHub-hosted runner and does not start or wait for the self-hosted VM
