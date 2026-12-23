# Proposal

## Why

The thesis work is done. Its last open question, whether R = 1 moves the critical path out of the SHA-3 blocks, was answered by run `51096248599` (`keccak-one-round-per-cycle`, ADR-0005). The project's goal is now a chip that can be fabricated: the CV-X-IF Keccak coprocessor in a Basilisk SoC whose GDS passes IHP's signoff and whose timing is met.

The repository still describes and builds the thesis set-up. The MMIO accelerator is in the SoC only as the ISE's comparison arm, and the `sha3-evaluation` spec, the result reports and their generators exist to measure the ISE against it. No spec says what "fabricable" means, so no run can be checked against it. Today's best run fails on three counts:

- setup timing: `grt` WNS −10.59 ns at 11.0 ns;
- hold timing: −6.49 ns on a Hyperbus output constraint;
- its `final` stage never ran.

## What Changes

- **BREAKING: the MMIO accelerator is removed from the SoC.**
  - `keccak_mmio`, its unit testbenches and power harness, the SoC instance and the external AXI subordinate region (`0x5000_0000`) go.
  - So do `keccak_mmio.h`, the MMIO paths in `sw/lib/sha3.c` and in the benchmarks, and `sha3_kat_mmio`.
  - The MMIO entries in the build, CI, synthesis, route-patch and die-render files are removed too.
  - The coprocessor, its instruction encodings and its software are unchanged, and R stays 1.
- **The thesis record is frozen, not deleted.**
  - The last commit with both arms is tagged `thesis-final`.
  - `docs/custom-isa-extension.md`, `docs/results/*` and ADR-0003/0005 each get a dated banner: the thesis is complete, the figures are historical, and the tag reproduces them.
  - `scripts/sha3_eval.py` and `scripts/sha3_ppa.py` stay at that tag and are removed from `main`, since nothing current regenerates those reports. The coprocessor's block synthesis and power targets stay; only their MMIO entries go.
- **`sha3-evaluation` is retired.** The one requirement that still matters for the chip, the NIST known-answer correctness gate, moves to `keccak-coprocessor` and is narrowed to the coprocessor. Software baselines, cycle-count fits, the paper comparison, the R sweep, the crossover and the design-point comparisons go.
- **A tapeout-readiness definition.** A new capability states when a P&R run is a tapeout candidate:
  - **timing:** setup and hold met in every clock group and corner at post-route STA, at a system clock period stated in one place;
  - **routing:** detailed routing converged and the antenna check clean, with `final` completed;
  - **DRC:** every part of full signoff DRC finished on the filled GDS, and nothing left unwaived;
  - **function:** the candidate's commit passes the fast lane's SoC simulation and unit testbenches;
  - **retention:** the candidate's GDS and reports kept beyond the 30-day artifact window, as assets of a GitHub release.

  The `final` stage gains a post-route timing report from extracted parasitics: setup at the PDK's slow corner, which the flow does not define today, and hold at the fast corner. A readiness check evaluates a named run against each criterion. This change does not produce a candidate. Closing timing and DRC are later changes against this definition.
- **The P&R lane cleans up after itself.** Restored checkpoints are deleted when the job ends. Leftover copies filled the VM disk and cost `51096248599` its `final` stage.
- **The documentation follows the new goal:** `README.md`, `AGENTS.md`, `openspec/config.yaml`'s context, `docs/infra-plan.md` (a new tapeout phase that lists the gaps above), `hw/coproc/README.md`, and a new ADR-0006 that records the refocus and the arm's removal.

Flow stages touched:
- **RTL:** remove `keccak_mmio` and the SoC's external AXI subordinate.
- **sim:** unit testbenches and the Xcelium test list lose the MMIO entries. Verilator `sim-soc` runs unchanged.
- **synth:** the keep-hierarchy selector and block-synth targets for `keccak_mmio`.
- **backend:** the route patch entry and the die-render outline, a slow corner in the timing set-up, and post-route timing in `final`. The readiness check reads the P&R and DRC outputs.
- **CI:** `sim-unit`/`synth-coproc` block lists, and the P&R lane's checkpoint cleanup.
- **sw:** MMIO driver, library paths and test.

## Capabilities

### New Capabilities

- `tapeout-readiness`: when a P&R run counts as a tapeout candidate, namely timing, routing, signoff DRC and the retention of its outputs, and the check that reports each criterion for a named run.

### Modified Capabilities

- `keccak-mmio-accelerator`: every requirement removed. The capability is retired with the hardware.
- `sha3-evaluation`: every requirement removed. The capability is retired, and its known-answer gate moves to `keccak-coprocessor`.
- `keccak-coprocessor`: adds the known-answer correctness gate, covering the coprocessor only. The interrupt-constraint requirement no longer refers to "benchmark programs in this change".
- `pnr-flow`: the timing set-up defines the slow corner, and `final` writes a post-route timing report from extracted parasitics.
- `ci-pipeline`: the coprocessor-check graduation requirement no longer names the accelerator. The P&R lane deletes restored checkpoints when it ends.
- `agent-tooling`: `AGENTS.md`'s overview describes the project goal, not a thesis.

## Impact

- **Removed files:**
  - `hw/coproc/keccak_mmio.sv`;
  - `hw/coproc/tb/{keccak_mmio_tb_pkg.sv, keccak_mmio_tb_top.sv, tb_keccak_mmio.cpp, tb_keccak_mmio_power.cpp}`;
  - `sw/include/keccak_mmio.h` and `sw/tests/sha3_kat_mmio.spm.c`;
  - `scripts/sha3_eval.py` and `scripts/sha3_ppa.py`;
  - `openspec/specs/keccak-mmio-accelerator/` and `openspec/specs/sha3-evaluation/` (on archive).
- **Changed files:**
  - `hw/iguana_soc.sv` and `hw/iguana_pkg.sv`;
  - `Bender.yml`, `hw/coproc/coproc.mk` and `hw/coproc/keccak_pkg.sv`;
  - `sw/lib/sha3.c`, `sw/include/sha3.h`, `sw/tests/sha3_bench*.spm.c` and `sha3_kat_sw.spm.c`;
  - `target/ihp13/yosys/{project-synth.mk, block-synth.mk, scripts/block_metrics.py}`;
  - `target/ihp13/openroad/src/basilisk_route_patches.tcl` and `target/ihp13/artistic/newt.toml`;
  - `target/ihp13/openroad/scripts/init_tech.tcl` (slow corner) and `scripts/pnr/final.tcl` (post-route timing);
  - `.github/workflows/ci.yml` and `pnr.yml`;
  - the docs listed above.
- **New files:**
  - the readiness check (`scripts/tapeout_check.py`);
  - `docs/tapeout.md`, which records the current candidate, or that there is none, with each criterion's status;
  - `docs/adr/adr-0006-fabricable-chip-coprocessor-only.md`.
- **Results:** every SoC-level synthesis and P&R figure recorded so far includes the MMIO block, so none describes the new SoC. The next synth and P&R runs re-baseline them. `target/ihp13/yosys/synth-baseline.json` is the stock-SoC baseline and does not change.
- **Interaction with `fill-and-signoff-drc`:** that change provides fill and full DRC, and the readiness check reads its summary. Its own acceptance stays as it is: zero unwaived items is a target there, not a gate. Tapeout readiness is where zero becomes required.
- **Compute:** no long run is needed to merge. The fast lane is the gate. Synth and P&R on the new SoC follow as separate dispatches.
