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
