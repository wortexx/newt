# ci-pipeline Specification

## Purpose

Defines what runs automatically on every push and pull request against this repository, on a separate scheduled/on-demand full-synthesis lane, and on a weekly/on-demand place-and-route lane that owns its own self-hosted VM's lifecycle; which of those checks actually gate merges today; and how a currently-stubbed check is required to behave until the work that unblocks it lands.

## Requirements

### Requirement: CI runs on every push to main and every pull request

The system SHALL run a CI workflow on every push to `main` and on every pull request (which GitHub re-triggers on every subsequent push to that PR's branch), using the `newt-eda` container image on a GitHub-hosted runner. A push to a branch with no open pull request SHALL NOT trigger the workflow, so that a push to a branch already covered by an open PR does not also trigger a redundant, duplicate run of the same commit.

#### Scenario: PR opened against main

- **WHEN** a pull request is opened or updated against `main`
- **THEN** the CI workflow runs and reports a status for each of its jobs on the PR

#### Scenario: Further pushes to an open PR's branch

- **WHEN** a commit is pushed to a branch that already has an open pull request
- **THEN** the CI workflow runs once (via the `pull_request` trigger) for that commit, not twice

#### Scenario: Push directly to main

- **WHEN** a commit is pushed directly to `main` (e.g. a merge)
- **THEN** the CI workflow runs the same job set as it would for a PR

### Requirement: Lint job blocks on real findings

The system SHALL run a `lint` job that checks `bender sources` (dependency graph resolution), `verible-verilog-lint`, and `verilator --lint-only` against changed RTL, and SHALL fail the job (non-zero exit) if any of those report an error-level finding.

#### Scenario: Clean RTL change

- **WHEN** a PR's changed RTL passes `bender sources`, `verible-verilog-lint`, and `verilator --lint-only` with no errors
- **THEN** the `lint` job exits 0

#### Scenario: RTL change introduces a lint error

- **WHEN** a PR's changed RTL fails any of the three checks with an error-level finding
- **THEN** the `lint` job exits non-zero and the failing tool's output is visible in the job log

### Requirement: Software build job blocks on build failure

The system SHALL run an `sw` job that builds the existing test binaries with the riscv64 toolchain, and SHALL fail the job if the build does not complete successfully.

#### Scenario: sw/ builds cleanly

- **WHEN** `sw/tests/` builds successfully against the current RTL/config
- **THEN** the `sw` job exits 0

#### Scenario: sw/ fails to build

- **WHEN** a change breaks the riscv64 build of any existing test binary
- **THEN** the `sw` job exits non-zero and the compiler error is visible in the job log

### Requirement: Real jobs are required status checks

The system SHALL configure `main`'s branch protection so that the statuses of every fast-lane job that evaluates its real condition — `lint`, `sw`, `sim-unit`, `synth-coproc` and `sim-soc` — are required to pass before a PR can merge.

#### Scenario: lint or sw fails on a PR targeting main

- **WHEN** the `lint` or `sw` job fails on a PR targeting `main`
- **THEN** the merge button is blocked by branch protection until the job passes

#### Scenario: A graduated job fails on a PR targeting main

- **WHEN** any of `sim-unit`, `synth-coproc` or `sim-soc` fails on a PR targeting `main`
- **THEN** the merge button is blocked by branch protection until the job passes

#### Scenario: Required list matches the gating jobs

- **WHEN** `main`'s required-status-checks list is inspected
- **THEN** it contains exactly `lint`, `sw`, `sim-unit`, `synth-coproc` and `sim-soc`

### Requirement: A future stub job runs, names its blocker, and never gates merges

No fast-lane job is stubbed today. If a check is added later whose real implementation depends on work that has not landed yet, the system SHALL still run a job under that check's final name, SHALL make the job print which specific blocker it is waiting on, and SHALL make the job exit 0 regardless of the condition it cannot yet evaluate. Such a job SHALL NOT be added to `main`'s required status checks while stubbed. It graduates only through the explicit follow-up the graduation requirement describes.

#### Scenario: A stub job runs before its blocker clears

- **WHEN** a stubbed job runs on a PR and the work it depends on has not landed
- **THEN** the job exits 0 and its output names the blocker it is waiting on

#### Scenario: A stub job is never a required status check

- **WHEN** `main`'s required-status-checks list is inspected while a job is stubbed
- **THEN** that job's name does not appear in the required list

### Requirement: A stub job graduates to gating only via an explicit follow-up

Once the blocker a stub job names is resolved (coprocessor RTL exists and passes its own tests, or the Verilator green light passes), the system SHALL require that job to actually evaluate its real condition and fail on a real regression, and SHALL require it be added to `main`'s required status checks at that point — not automatically, but as a deliberate follow-up change.

For the coprocessor checks, the graduating change SHALL define their real conditions as follows. `sim-unit` SHALL run the unit testbenches of every block under `hw/coproc/` in an open-source simulator, and SHALL fail if any testbench reports a mismatch against its reference model or does not complete. `synth-coproc` SHALL synthesize every block under `hw/coproc/` on its own against the project's IHP SG13G2 cell library. It SHALL fail if synthesis errors, if the final synthesis `CHECK` report lists one or more problems, or if any of the flow's `check` passes reports a structural problem (a logic loop, conflicting drivers, or a used-but-undriven wire). The final report alone does not suffice: later passes resolve such structures before it runs. Neither job SHALL depend on the self-hosted runner or on a licensed simulator.

For the SoC check, `sim-soc` SHALL build the Verilator SoC model with the SoC's own CVA6 configuration applied, together with the test programs it runs, from the PR's own sources. It SHALL then run at least the platform boot program (`helloworld.spm.elf`) and one SHA-3 known-answer program that executes the CV-X-IF coprocessor instructions (`sha3_smoke.spm.elf`). It SHALL fail if the model or a program fails to build, if any program reports a failing exit code, if any run exceeds its simulation timeout, or if a run cannot start, for example because a program binary is missing. A failure of the model build or of a simulation run SHALL NOT be retried; only the network dependency checkout MAY be retried. `sim-soc` SHALL run on a GitHub-hosted runner, without the self-hosted VM or a licensed simulator.

#### Scenario: Verilator green light starts passing

- **WHEN** the `verilator-sim-flow` blocker is resolved and `make ig-sim-verilator` passes on the green-light test
- **THEN** a follow-up change updates `sim-soc` to fail on a real regression and adds it to the required-status-checks list

#### Scenario: Coprocessor RTL lands and sim-unit graduates

- **WHEN** the change that adds the Keccak coprocessor and accelerator RTL under `hw/coproc/` merges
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

### Requirement: Synth lane runs on a schedule and on demand, not per-PR

The system SHALL provide a full-synthesis CI lane, in a workflow separate from the per-PR fast lane, that runs on: a nightly schedule against `main`, a manual `workflow_dispatch`, and pull requests carrying the `full-synth` label (including re-runs on subsequent pushes to a PR while the label is present). It SHALL NOT run on unlabeled pushes or pull requests.

#### Scenario: Nightly run

- **WHEN** the scheduled trigger fires
- **THEN** the synth lane runs once against the current `main`

#### Scenario: Manual dispatch

- **WHEN** a user triggers the workflow via `workflow_dispatch`
- **THEN** the synth lane runs against the selected ref

#### Scenario: PR labeled full-synth

- **WHEN** the `full-synth` label is added to an open pull request, or a commit is pushed to a PR that already carries the label
- **THEN** the synth lane runs against that PR's head and reports its status on the PR

#### Scenario: Ordinary PR without the label

- **WHEN** a pull request without the `full-synth` label is opened or updated
- **THEN** the synth lane does not run for it

### Requirement: Synth lane never auto-executes a fork pull request's code

Because the synth lane runs on a self-hosted runner, the system SHALL NOT automatically run the synth lane against a pull request whose head branch is not part of the `wortexx/newt` repository itself, even when that pull request carries the `full-synth` label. Such a run SHALL require explicit maintainer approval before it executes.

#### Scenario: Same-repo branch carries the label

- **WHEN** a pull request from a branch of `wortexx/newt` itself carries the `full-synth` label
- **THEN** the synth lane runs automatically, per the labeled-PR requirement above

#### Scenario: Fork pull request carries the label

- **WHEN** a pull request from a fork carries the `full-synth` label
- **THEN** the synth lane does not run automatically against it; it runs only after a maintainer explicitly approves that run

### Requirement: Synth lane runs the full pickle-to-netlist flow

The synth lane SHALL run the complete hardware-generation, pickling, and monolithic yosys synthesis flow (`ig-hw-all`, then `pickle-all`, then `synth-all`) inside the `newt-eda` container, regenerating all flow inputs (including the bender sources manifest) in-container from a fresh checkout. It SHALL use the monolithic synthesis path, not the hierarchical one (known broken on this design).

#### Scenario: Flow runs end to end

- **WHEN** the synth lane runs on a revision where the flow is healthy
- **THEN** pickling and synthesis complete and a technology-mapped netlist is produced

#### Scenario: Pickle is never stale

- **WHEN** the synth lane runs on a revision that changed RTL since the last run
- **THEN** the synthesized netlist reflects that revision's RTL (pickling ran in the same job; no checkpoint or manifest from an earlier run or the developer's host is reused)

### Requirement: Synth lane publishes netlist and reports as artifacts

The synth lane SHALL upload the synthesized netlist and the synthesis report directory as workflow artifacts with a bounded retention period, so a run's outputs can be inspected and compared without re-running the ~3 h flow.

#### Scenario: Successful run uploads outputs

- **WHEN** a synth-lane run completes synthesis
- **THEN** the netlist and the report files are downloadable as artifacts of that run

#### Scenario: Failed run still uploads what exists

- **WHEN** a synth-lane run fails after producing logs or partial reports
- **THEN** whatever reports and logs exist are still uploaded to aid diagnosis

### Requirement: Synth lane posts a metrics summary compared against a checked-in baseline

The synth lane SHALL extract cell count, chip area, and DFF count from the synthesis reports, and WNS from a static-timing run of the produced netlist, and SHALL post them in the run's summary alongside each metric's delta versus a baseline file checked into the repository. The baseline SHALL only change via a deliberate commit (seeded from the Phase 1 adoption-gate reference run), never automatically from a CI run.

#### Scenario: Summary on a successful run

- **WHEN** a synth-lane run completes synthesis and timing analysis
- **THEN** the run summary shows cell count, chip area, DFF count, and WNS, each with its absolute value and delta vs the checked-in baseline

#### Scenario: Baseline is stable across runs

- **WHEN** two synth-lane runs execute against the same revision
- **THEN** both compare against the same checked-in baseline values; neither run rewrites the baseline

### Requirement: Synth lane fails only on flow failure or design-check problems, and never gates merges

The synth lane SHALL exit non-zero when any flow stage fails or when the yosys `CHECK` report contains one or more problems. It SHALL NOT fail because a metric drifted from the baseline (drift is reported in the summary only), and its job SHALL NOT be added to `main`'s required status checks.

#### Scenario: Yosys CHECK reports a problem

- **WHEN** synthesis completes but the `CHECK` report contains at least one problem
- **THEN** the synth-lane job exits non-zero

#### Scenario: Metrics drift but flow is clean

- **WHEN** synthesis completes with 0 `CHECK` problems and a metric differs from the baseline
- **THEN** the job exits 0 and the summary shows the drift

#### Scenario: Synth lane is not a required check

- **WHEN** `main`'s branch protection required-status-checks list is inspected
- **THEN** the synth-lane job name does not appear in it

### Requirement: P&R lane runs weekly, on demand, and on tags — never per-PR

The system SHALL provide a P&R CI lane, in a workflow separate from the fast and synth lanes, that runs on: a weekly schedule against `main`, a manual `workflow_dispatch`, and pushed tags/releases. It SHALL NOT run on pushes or pull requests (labeled or otherwise), so no fork-sourced code can ever reach it via a PR event.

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

- **WHEN** a tag is pushed
- **THEN** the P&R lane runs against that tag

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

### Requirement: P&R lane starts the VM before the job and deallocates it after

The lane SHALL start the self-hosted runner VM from a GitHub-hosted job before the P&R job runs, and SHALL deallocate the VM from a GitHub-hosted job after the P&R job ends, including when the P&R job fails, times out, or is cancelled — except when deallocating would interrupt or starve another workflow's job on the same runner (see the coexistence requirement). Deallocation failure SHALL be loudly visible in the run's outcome, not silently ignored.

#### Scenario: Normal run lifecycle

- **WHEN** a P&R lane run completes (success or failure)
- **THEN** the VM is deallocated by the lane's own stop step without human action

#### Scenario: Stop step cannot deallocate

- **WHEN** the deallocate call fails
- **THEN** the workflow run is marked failed (or otherwise visibly flags the VM as still running) so the cost leak is noticed

### Requirement: GitHub-to-Azure authentication uses OIDC with no long-lived stored secrets

The lane's Azure operations (VM start/deallocate, checkpoint upload) SHALL authenticate via GitHub's OIDC federation to an Azure identity scoped to only the resources this lane needs. No Azure client secret, certificate, or other long-lived credential SHALL be stored in the repository or its GitHub secrets.

#### Scenario: Workflow authenticates

- **WHEN** the start, stop, or upload step needs Azure access
- **THEN** it obtains a short-lived token via OIDC federation and the repo's secret store contains no Azure credential material

#### Scenario: Identity scope is bounded

- **WHEN** the federated identity's role assignments are inspected
- **THEN** they cover only the lane's VM operations and its checkpoint storage, not subscription-wide privileges

### Requirement: Fixed-time auto-shutdown must not kill in-flight lane runs

Once the lane's start/stop automation is active, the system SHALL NOT rely on a fixed wall-clock auto-shutdown that deallocates the VM regardless of running jobs (the mechanism that previously cancelled a synth run mid-flight). Any remaining cost backstop SHALL only deallocate a VM that has no CI job running on it.

#### Scenario: Multi-day P&R run crosses the old shutdown hour

- **WHEN** a P&R run is in progress at a time of day when the old fixed auto-shutdown would have fired
- **THEN** the run continues uninterrupted

#### Scenario: VM idle with no jobs

- **WHEN** the VM is running with no CI job active or queued against its runner
- **THEN** the cost backstop deallocates it (or the stop automation already has)

### Requirement: P&R lane coexists with the synth lane on the shared runner

Because the P&R and synth lanes share one runner VM, the system SHALL serialize their jobs rather than fail on contention, and the P&R lane's deallocate step SHALL NOT power off the VM while a synth-lane job is running or queued on that runner. A synth-lane run delayed behind a multi-day P&R run is accepted behavior, not an error.

Because the two lanes also share that runner's single checkout workspace, and any job's checkout is free to clean every untracked file in it, the P&R lane SHALL NOT keep any output that a later job of the same run still needs — in particular its stage checkpoints and their netlist-identity marker — only in the shared workspace while the runner is free for another job. Another lane's job running on the runner between the P&R job and the checkpoint upload SHALL NOT cause any checkpoint to be lost.

#### Scenario: Nightly synth fires during a P&R run

- **WHEN** the synth lane's schedule fires while the P&R job occupies the runner
- **THEN** the synth job queues and runs after the P&R job, and the P&R stop step leaves the VM up for it

#### Scenario: Runner is free at stop time

- **WHEN** the P&R job ends and no other job is running or queued on the runner
- **THEN** the stop step deallocates the VM

#### Scenario: Synth job takes the runner between the P&R job and the checkpoint upload

- **WHEN** the P&R job has finished and a queued synth-lane job is assigned the runner — and cleans the shared workspace — before the P&R run's checkpoint upload job starts
- **THEN** the checkpoint upload still finds every checkpoint the P&R job saved, uploads them to Blob storage under the P&R run's ID, and the synth job's own outcome is unaffected

### Requirement: P&R lane publishes routing outputs and preserves checkpoints

The lane SHALL upload the flow's reports and logs as workflow artifacts with bounded retention — even when the run fails — SHALL upload the routed design (DEF) whenever detailed routing produces one, and SHALL upload the flow's stage checkpoints to Azure Blob storage governed by a ~30-day lifecycle expiry, so a failed or stopped run can be resumed or diagnosed without re-running days of flow.

A DEF is published conditionally rather than on every successful run because detailed routing is best-effort by design (see `pnr-flow`: success is gated through global route). A run can therefore legitimately exit 0 without a routed design — on a congestion-bound design that is an expected measurement result, not a lane failure — and the absence of a DEF SHALL be reported rather than silently producing an empty artifact or failing the run.

The checkpoint upload SHALL distinguish "nothing was saved" from "what was saved is gone": when the P&R job completed successfully but no checkpoint is available to upload, the upload job SHALL fail with a visible error rather than report nothing to do and succeed. When the P&R job did not complete (failed, cancelled, or timed out) the upload job SHALL upload whatever checkpoints exist and SHALL state, in its log, why there may be none.

#### Scenario: Successful run publishes outputs

- **WHEN** a P&R run exits 0 and detailed routing produced a routed design
- **THEN** the DEF and reports are downloadable as workflow artifacts and the run's checkpoints exist in Blob storage

#### Scenario: Run exits 0 without a routed design

- **WHEN** a P&R run exits 0 because global route completed, but detailed routing did not produce a routed design
- **THEN** the reports and checkpoints are still published, the run's summary states that no DEF was produced and which stage prevented it, and the run is not marked failed

#### Scenario: Failed run still publishes diagnostics

- **WHEN** a P&R run fails partway
- **THEN** the reports/logs produced so far are uploaded as artifacts and the checkpoints saved before the failure exist in Blob storage

#### Scenario: Successful flow but no checkpoints to upload

- **WHEN** the P&R job completed successfully and the checkpoint upload finds no checkpoint to upload
- **THEN** the upload job fails with an error naming where it looked, so the missing checkpoints are noticed in the run's outcome instead of being discovered at the next resume attempt

#### Scenario: Old checkpoints expire

- **WHEN** a checkpoint object is older than the lifecycle rule's threshold
- **THEN** Azure removes it without manual intervention

### Requirement: P&R lane job status follows the flow's gate and never gates merges

The P&R job SHALL exit non-zero exactly when the flow does (a stage up to and including global route failed, per `pnr-flow`), SHALL NOT fail on detailed-route non-convergence or timing non-closure, and SHALL NOT be added to `main`'s required status checks.

#### Scenario: Detailed route stops at its budget

- **WHEN** the flow exits 0 with detailed routing unconverged
- **THEN** the P&R job succeeds and its summary reports the routing outcome

#### Scenario: Not a required check

- **WHEN** `main`'s branch protection required-status-checks list is inspected
- **THEN** no P&R lane job name appears in it

### Requirement: Infrastructure templates are validated on every pull request that touches them

The system SHALL run, on a GitHub-hosted runner, a check that compiles and lints the infrastructure templates on every pull request (and every push to `main`) that changes files under the infrastructure directory. The check SHALL fail on any compile error or lint error. It SHALL NOT authenticate to Azure, SHALL NOT preview or apply deployments, and SHALL NOT require any secret or environment — validation is purely local to the checkout, so the CI identity's scope is never widened for it.

#### Scenario: Template error on a PR

- **WHEN** a pull request changes an infrastructure template so it no longer compiles or fails a lint rule
- **THEN** the check fails and the error is visible in the job log

#### Scenario: Clean template change

- **WHEN** a pull request changes infrastructure templates that compile and lint cleanly
- **THEN** the check exits 0

#### Scenario: PR does not touch infrastructure

- **WHEN** a pull request changes no file under the infrastructure directory
- **THEN** the infrastructure validation check does not run

#### Scenario: No Azure access

- **WHEN** the validation job's configuration is inspected
- **THEN** it declares no Azure login step, no environment, and no OIDC token permission

### Requirement: Third-party actions are referenced by immutable commit SHA

Every workflow step that uses an action published outside the `actions/` organization SHALL reference it by a full 40-character commit SHA, not by a branch, a floating major tag, or a release tag. Each such reference SHALL carry a trailing comment naming the human-readable version the SHA corresponds to, so the intended version stays legible in review. Actions published by GitHub under `actions/` MAY be referenced by major tag, as GitHub controls that namespace and the repository's threat model treats it as trusted.

This exists because a mutable tag can be repointed by a compromised or careless upstream without any change in this repository, silently altering what executes on runners that hold Azure OIDC federation and registry write credentials.

#### Scenario: Workflow adds a third-party action

- **WHEN** a workflow step is added or edited to use an action outside the `actions/` organization
- **THEN** its `uses:` value is a 40-character commit SHA with a trailing version comment, and a tag-only reference is treated as a defect

#### Scenario: Third-party action is upgraded

- **WHEN** a third-party action is moved to a newer release
- **THEN** both the pinned SHA and its trailing version comment are updated together, so the comment never names a version the SHA does not point at

#### Scenario: First-party action reference

- **WHEN** a workflow step uses an action under the `actions/` organization
- **THEN** a major-tag reference such as `actions/checkout@v7` satisfies this requirement

### Requirement: Action dependencies are watched for new releases

The repository SHALL configure automated dependency updates for the `github-actions` ecosystem covering `.github/workflows/`, such that a new release of any action referenced there surfaces as a pull request against this repository without human polling. Those pull requests SHALL be subject to the same required status checks as any other pull request, and SHALL NOT be merged automatically.

This exists because the pipeline's action dependencies previously drifted three major versions behind unnoticed; nothing in the repository was watching them.

#### Scenario: Upstream publishes a new action release

- **WHEN** an action referenced by a workflow publishes a new release
- **THEN** a pull request proposing the updated reference appears on this repository without anyone checking upstream manually

#### Scenario: Update pull request runs CI

- **WHEN** such a pull request is opened
- **THEN** the standard pull-request lane runs against it and its result gates the merge exactly as for a human-authored pull request

#### Scenario: SHA-pinned action is updated

- **WHEN** the update targets a third-party action pinned by commit SHA
- **THEN** the proposed change updates the SHA and its version comment together, preserving the pinning requirement above

### Requirement: Workflows run only on action releases their runners support

Every action reference used by a workflow SHALL be a release whose required runtime is supported by every runner that workflow can execute on, including the self-hosted runner used by the synth and P&R lanes. A runner that cannot satisfy a referenced action's runtime floor SHALL be brought up to a supporting version before that reference lands on a lane targeting it.

This exists because the self-hosted runner's lifecycle is independent of this repository — it is deallocated between runs and updates on its own schedule — so an action release the hosted runners support is not automatically one the self-hosted runner supports.

#### Scenario: Action requires a newer runner than the self-hosted lane provides

- **WHEN** an action reference on a self-hosted lane requires a runner version newer than the one installed on that runner
- **THEN** the mismatch is resolved by updating the runner before the reference is relied on, and the lane is not left referencing an action its runner cannot execute

#### Scenario: Self-hosted lane runs after an action upgrade

- **WHEN** the synth or P&R lane next executes following an action version change
- **THEN** its steps start and run to their normal outcome rather than failing on an unsupported action runtime

### Requirement: Dependency checkout does not depend on the legacy buildroot git server

Every CI lane that checks out the project's dependencies SHALL fetch the buildroot repository, reached as a nested submodule of Cheshire's `cva6-sdk`, over HTTPS from buildroot's GitLab project, `https://gitlab.com/buildroot.org/buildroot.git`, and SHALL NOT contact `git://git.buildroot.net`. The redirect SHALL apply to every git invocation in the lane, including those made by the dependency manager inside the job container, and SHALL resolve to the same commit the pinned `cva6-sdk` revision records. Transient-fault retries around the dependency checkout SHALL remain in place for the lane's other remotes.

#### Scenario: Legacy buildroot server unreachable

- **WHEN** `git://git.buildroot.net` resets or refuses every connection while a CI lane checks out its dependencies
- **THEN** the checkout still succeeds, with buildroot at the commit pinned by `cva6-sdk`, and the lane proceeds to its own steps

#### Scenario: The redirect reaches nested submodules

- **WHEN** a CI job that checks out dependencies resolves the legacy buildroot URL (`git ls-remote --get-url git://git.buildroot.net/buildroot`), inside its job container where it has one
- **THEN** it resolves to `https://gitlab.com/buildroot.org/buildroot.git`, and the job fails before its dependency checkout if it does not

### Requirement: P&R lane publishes the streamed GDS

When a P&R run produces a routed DEF, the lane SHALL stream it to GDS and upload the gzipped GDS and its stream log as a workflow artifact separate from the DEF, with bounded retention. A failed stream SHALL be reported in the run summary and SHALL NOT change the run's result. Without a DEF, the lane SHALL skip the stream.

#### Scenario: Routed run publishes a GDS

- **WHEN** a P&R run produces `basilisk.final.def`
- **THEN** a `basilisk-pnr-gds` artifact with `basilisk.gds.gz` and the stream log is downloadable from the run, and the summary states the GDS size and the number of empty IO cell instances

#### Scenario: Stream fails on a routed run

- **GIVEN** the P&R flow exits 0 and produced a DEF
- **WHEN** the GDS stream exits non-zero
- **THEN** the run is not marked failed, the summary states that the stream failed, and the stream log is still uploaded

#### Scenario: No DEF, no stream

- **WHEN** a P&R run ends without a routed DEF
- **THEN** the stream step does not run, and the summary's existing "no DEF" line is the only report of it

### Requirement: P&R lane publishes the sealed GDS and the minimal DRC result

When the lane has streamed a GDS, it SHALL seal it and run the minimal DRC on the finished GDS. The finished GDS is the logo GDS when the logo step succeeded, and the sealed GDS otherwise. It SHALL upload the sealed GDS, the DRC report database and the DRC summary as a workflow artifact with bounded retention. The run summary SHALL state the number of non-waived DRC items and which GDS was checked. A failed seal or DRC step, or non-waived items, SHALL be reported in the summary and SHALL NOT change the P&R run's result. Without a streamed GDS, the lane SHALL skip both steps.

#### Scenario: Routed run publishes the sealed GDS and DRC

- **WHEN** a P&R run produces `basilisk.gds.gz`
- **THEN** a `basilisk-pnr-drc` artifact with `basilisk.sealed.gds.gz`, the report database and the summary is downloadable from the run, and the run summary states the count of non-waived DRC items and the GDS they came from

#### Scenario: DRC checks the logo GDS

- **GIVEN** the logo step merged the logo
- **WHEN** the DRC step runs
- **THEN** it checks `basilisk.logo.gds.gz`, and the summary says so

#### Scenario: DRC finds non-waived items

- **GIVEN** the P&R flow exits 0 and the GDS was streamed and sealed
- **WHEN** the minimal DRC reports non-waived items
- **THEN** the run is not marked failed, the summary states the count and the first rules, and the artifact is still uploaded

#### Scenario: No streamed GDS

- **WHEN** a P&R run ends without `basilisk.gds.gz`
- **THEN** the seal and DRC steps do not run, and the summary says they were skipped

### Requirement: P&R lane publishes the logo GDS and the die render

When the lane has sealed a GDS, it SHALL merge the logo into it and render the result. It SHALL upload the logo GDS, the logo geometry report and the render images as a workflow artifact separate from the DRC artifact, with bounded retention. The run summary SHALL state whether the logo was merged, with how many features, and whether the render was written. A failed logo or render step SHALL be reported in the summary and SHALL NOT change the run's result. Without a sealed GDS, the lane SHALL skip both steps.

#### Scenario: Routed run publishes the artwork

- **WHEN** a P&R run produces `basilisk.sealed.gds.gz`
- **THEN** a `basilisk-pnr-artwork` artifact with `basilisk.logo.gds.gz`, the logo geometry report and the plain and annotated render images is downloadable from the run, and the summary states the logo feature count

#### Scenario: Logo step fails

- **GIVEN** the P&R flow exits 0 and the GDS was sealed
- **WHEN** the logo merge fails
- **THEN** the run is not marked failed, the summary names the failure, the DRC runs on the sealed GDS, and the render step is skipped

#### Scenario: No sealed GDS

- **WHEN** a P&R run ends without `basilisk.sealed.gds.gz`
- **THEN** the logo and render steps do not run, and the summary says they were skipped
