# Tasks

Tags:

- **[edit]**: plain editing, checked with cheap local validation (`openspec validate`, `git grep`, a script run on saved outputs).
- **[eda]**: needs the `newt-eda` tools locally (Verilator, OpenROAD or the RISC-V GCC), runs in minutes.
- **[long-run]**: a synth or P&R dispatch on the VM. Always ask the user first.

## 1. Freeze the thesis record (design D1, D8)

- [x] 1.1 **[edit]** Ask the user to confirm, then create the annotated tag `thesis-final` on `34b8f12` and push it. Verify that `git ls-remote --tags origin thesis-final` returns `34b8f12`.
  *Done 2026-12-23 (user confirmed).* First created on `34b8f12`. That push started P&R run `51325703961` (the lane triggers on every tag), which the user cancelled. *Moved the same day (user decision)* to `ee43c26`: both arms at R = 6 with the public IO ring, the design point of reference run `48740858196`; the four frozen reports are byte-identical at both commits. The P&R workflow was disabled for the push and re-enabled after, so no run started. `git ls-remote --tags origin 'thesis-final^{}'` returns `ee43c2653531`.
- [x] 1.2 **[edit]** Add a dated banner to `docs/custom-isa-extension.md`, `docs/results/sha3-evaluation.md`, `sha3-ppa.md`, `sha3-ise.md` and `sha3-mmio-uncached.md`. The banner says the thesis is complete, that the figures are historical and include the removed MMIO arm, and that tag `thesis-final` reproduces them. Verify with `git grep -L "thesis-final" -- docs/custom-isa-extension.md 'docs/results/*.md'`, which should print nothing.
  *Done 2026-12-23.* The banners also say that the reports were generated at R = 6 and not regenerated at R = 1. Since the tag moved to `ee43c26` (task 1.1), they say the tag holds the reports and generators at the R = 6 design point they measured.
- [x] 1.3 **[edit]** Delete `scripts/sha3_eval.py` and `scripts/sha3_ppa.py`. Verify that `git grep -n "sha3_eval\|sha3_ppa" -- ':!openspec/changes/archive' ':!docs/results'` hits only the banners, ADRs and this change.
  *Done.* The `sw/` comments that named the generators now point to the tag. `pass-deliberate-early-stops` still names `sha3_ppa.py` in one already-closed task; that change is left as it is.
- [x] 1.4 **[edit]** Write `docs/adr/adr-0006-fabricable-chip-coprocessor-only.md` in the ADR-0005 format. It covers the decision, the context (thesis done, run `51096248599`), the alternatives (keep the arm disabled by a parameter, keep it in the SoC) and the consequences (stale SoC figures, a new readiness definition). Add a status line pointing to ADR-0006 in ADR-0003 and ADR-0005. Verify that the links resolve (`grep -o '([^)]*\.md)'` plus `ls`).

  *Done.* ADR-0006 is written, and ADR-0003 (partly superseded) and ADR-0005 carry status notes. Every relative link in the touched docs resolves.
## 2. Remove the MMIO arm from the RTL (design D2)

- [x] 2.1 **[edit]** Delete `hw/coproc/keccak_mmio.sv` and `hw/coproc/tb/{keccak_mmio_tb_pkg.sv, keccak_mmio_tb_top.sv, tb_keccak_mmio.cpp, tb_keccak_mmio_power.cpp}`. Remove the entries from `Bender.yml` and the MMIO rules from `hw/coproc/coproc.mk`. Update the shared-datapath comment in `keccak_pkg.sv`.
  *Done.*
- [x] 2.2 **[edit]** In `hw/iguana_pkg.sv`, set `AxiExtNumSlv`/`AxiExtNumRules` to 0, and remove the `AxiOutKeccak*` constants and the MMIO wording in the `KeccakRoundsPerCycle` comment. In `hw/iguana_soc.sv`, remove `i_keccak_mmio`, and keep or tie off the `axi_ext_slv_*` arrays as design D2 says.
  *Done.* The pre-MMIO wiring is restored: Cheshire's port is left open (`( )`, `'0`), and the package sets no `AxiExt*` field, so Cheshire's default of 0 applies. No zero-width arrays. No pickle patch or sed rule referred to the region.
- [x] 2.3 **[eda]** Verify:
  - `make ig-coproc-unit` passes for `keccak_cvxif` at every R;
  - the lint job's command passes locally;
  - `make ig-sim-verilator` runs `helloworld` and `sha3_smoke` to PASS;
  - `git grep -n "keccak_mmio\|AxiOutKeccak" -- hw Bender.yml` prints nothing.
  *Done 2026-12-23.* In `newt-eda`: `ig-coproc-unit` passes (6 testbenches). The Verilator SoC model builds, `helloworld` passes (216,760 cycles) and `sha3_smoke` passes (616,192 cycles). PR #137's fast lane is green, `lint` included. The `git grep` is empty. Locally the model needed the original FMA and bootrom files, because the Rancher share does not follow `.bender` symlinks that carry `com.apple.provenance`.
- [x] 2.4 **[edit]** Rewrite `hw/coproc/README.md` for one block: remove the MMIO sections and the comparison wording, and keep the R = 1 timing paragraph. Verify with `git grep -n -i "mmio\|comparison arm" -- hw/coproc/README.md`, which should print nothing.

  *Done.* The only remaining hit is the intended history pointer to ADR-0006 and the tag.
## 3. Remove the MMIO software paths

- [x] 3.1 **[edit]** Delete `sw/include/keccak_mmio.h` and `sw/tests/sha3_kat_mmio.spm.c`. Remove `SHA3_IMPL_MMIO_*` and `SHA3_FIRST_MMIO` from `sha3.h`/`sha3.c`, and change the loop bounds in `sha3_kat_sw`, `sha3_bench` and `sha3_bench_long` to `SHA3_NUM_IMPLS`.
  *Done.* `sha3_bench_long` stays, measuring the two ISE back-ends on uncached messages.
- [x] 3.2 **[eda]** Verify that `make ig-sw-all` builds every test with no warning about the removed symbols, that `sha3_kat_ise.spm.elf` is still built, and that `git grep -n -i "mmio" -- sw` prints nothing.

  *Done.* `ig-sw-all` in `newt-eda` builds every test. The only warnings are the pre-existing RWX-segment and XKCP `-Wmaybe-uninitialized` ones. `sha3_kat_ise.spm.elf` is built, and the stale `sha3_kat_mmio` ELF and dump were deleted.
## 4. Flow configuration and CI entries

- [x] 4.1 **[edit]** Remove the `*/i_keccak_mmio` selector from `project-synth.mk`, the MMIO block from `block-synth.mk` (targets, `POWER_ARGS_*`) and from `block_metrics.py`, the `i_keccak_mmio` route patch, and the `newt.toml` outline. Verify that `git grep -n "i_keccak_mmio\|keccak_mmio" -- target` prints nothing.
  *Done.* `block-synth.mk` also drops the stale `-I$(COPROC_AXI_DIR)/include`. The `keccak_cvxif` `POWER_ARGS_*` are still the R = 6 pacing, unchanged here (dropped in `keccak-one-round-per-cycle`).
- [x] 4.2 **[edit]** Remove the MMIO entries from `ci.yml`'s `sim-unit`, `synth-coproc` and lint file lists, and the stale comment about `keccak_mmio_tb_pkg.sv`. Verify with `actionlint .github/workflows/ci.yml`, and with the PR's fast lane: `lint`, `sw`, `sim-unit`, `synth-coproc` and `sim-soc` all green.

  *Done.* `actionlint` reports nothing new against `main`, and PR #137's `lint`, `sw`, `sim-unit`, `synth-coproc` and `sim-soc` all pass.
## 5. Post-route timing in `final` (design D4)

- [x] 5.1 **[edit]** Add the `slow` corner to `init_tech.tcl`. It loads the stdcell and SRAM `slow_1p08V_125C` libraries, and `sg13g2_io`'s `typ` library with a logged substitution, keeping `tt` as the first corner.
  *Done, opt-in.* No repair or report command names a corner, so the slow corner is loaded only when `pnr_signoff_corners` is set, and only `final.tcl` sets it. Spec and design D4 were updated to match. The delay line's slow view is its `max.lib`.
- [x] 5.2 **[edit]** Choose and vendor the OpenRCX rules file for SG13G2 from OpenROAD-flow-scripts at a pinned commit, with its licence and source recorded. This settles the design's open question.
  *Done.* ORFS `7747f88f70daaeb63f43ce36e71829707b7e3fa7`, SHA-256 `ffda02d5…a905`, `LayerCount 7`. *Revised 2026-12-23 (user decision):* the file is fetched by `make rcx-rules` (`scripts/fetch_rcx_rules.sh`) and checked against its digest, not committed, because the platform directory has no licence file of its own. This follows croc's pinned-manifest pattern. Tested in `newt-eda`: a fresh fetch, an idempotent re-run, and a wrong digest that fails and removes the file.
- [x] 5.3 **[edit]** In `final.tcl`, extract parasitics and write `basilisk.final.timing.rpt`: setup WNS/TNS and worst path per path group at `slow`, hold the same at `fast`. Write a `final-timing` status row, or `not computed` with the reason. The DEF is still written either way.
  *Done.* `scripts/pnr/final_timing.tcl`. It re-applies `basilisk_postcts.sdc` first: `pnr_load` reads only `basilisk.sdc`, so the stages after `cts` report with ideal clocks. This OpenSTA has no per-corner `report_wns`/`report_tns`, so the per-corner WNS/TNS come from `sta::worst_slack_scene`/`total_negative_slack_scene_cmd`, and each group gets its worst slack and path. `final`'s default budget rises from 1 h to 4 h.
- [x] 5.4 **[eda]** In `newt-eda`, load the tech set-up and verify `report_corners` lists `slow`, `tt` and `ff` with the substitution logged. Run extraction and the report on the `mc_delay` macro's flow, or on another small routed design, to check that the commands and the report format work. The SoC-level check is task 7.2.
  *Done 2026-12-23.* In `newt-eda`, three corners were defined, and a two-flop netlist was placed, routed (`drt`, 0 violations), extracted (`RCX-0045`: 4 nets) and reported. `slow` setup WNS was −0.240 ns against −0.038 at `tt`. The report parses with `tapeout_check.py`.
- [x] 5.5 **[edit]** Document the new report and the corner set-up in `docs/pnr-pipeline.md`. Verify that its stage table names `basilisk.final.timing.rpt` and the `final-timing` status row.

  *Done.*
## 6. Readiness check and record (design D3, D5)

- [x] 6.1 **[edit]** Write `scripts/tapeout_check.py` as design D3 describes: one function per criterion, a table on stdout, and exit 0 only when all are met. Add the SPDX header.
  *Done.*
- [x] 6.2 **[edit]** Verify on `../pnr-artifacts/51096248599` with `--offline`. Routing fails, naming `final`. Timing is not evaluated. DRC is not evaluated (no signoff run). Function and retention are not evaluated. The exit code is non-zero. Then verify on scratchpad fixtures:
  - a passing set exits 0;
  - a hold violation fails timing, naming the endpoint;
  - a timed-out DRC part fails DRC, naming the part;
  - an SDC `set_false_path` without a comment fails timing, naming the constraint.
  *Done.* On `51096248599`: routing failed (`final` skipped, `drt` failed, no antenna count), timing not evaluated, and the SDC check found 8 undocumented exceptions. Fixtures, with a fake `gh` on `PATH`: pass → exit 0; hold → failed, naming group, slack and endpoint; antenna part timed out → DRC failed; uncommented `set_false_path` → timing failed, naming the line.
- [x] 6.3 **[edit]** Write `docs/tapeout.md`: the criteria (link the spec), "no tapeout candidate", the check's table for `51096248599`, the known gaps (setup −10.59 ns and Hyperbus hold −6.49 ns at `grt`, `final` missing, full DRC not yet run on any GDS, the I/O slow-view substitution), and the release procedure from design D5. Verify that every figure in it matches the check's output or a named report.

  *Done.* It includes the ideal-clock finding and the 8 SDC exceptions.
## 7. P&R lane cleanup (design D6)

- [x] 7.1 **[edit]** In `pnr.yml`, add the `if: always()` restore-cleanup step on the self-hosted runner, and log `df -h` of the work file system before the flow and after the cleanup. Verify with `actionlint`, and by reading the step's condition against the four outcomes in the spec (success, failure, cancel, no resume).
  *Done.* The step is in `upload-checkpoints`, which already runs `if: always()` on the VM after `pnr`. It now also needs `restore-checkpoints`, for its `resume_run` output, which is passed through `env:` and checked as numeric. All four outcomes run it. `actionlint` 1.7.7 reports nothing new against `main`.
- [ ] 7.2 **[long-run]** With the user's go-ahead, dispatch the synth lane on the merge commit, then one P&R run. Verify:
  - synthesis has no `i_keccak_mmio`, `i_keccak_cvxif`'s selector matches one instance, and there are 0 `CHECK` problems;
  - P&R logs the free space and leaves no `pnr-restore` copy;
  - if `final` runs, it writes `basilisk.final.timing.rpt`;
  - `tapeout_check.py` on the run reports every criterion.

  Record the figures in `docs/tapeout.md`.
- [x] 7.3 **[edit]** Limit `pnr.yml`'s tag trigger to `tapeout-*`, so that a tag such as `thesis-final` no longer starts a P&R run of its commit. Update `ci-pipeline` "P&R lane runs weekly, on demand, and on tags" to match. Verify with `actionlint` and `openspec validate --strict`.
  *Done 2026-12-23 (user decision).* Added after pushing `thesis-final` started run `51325703961`. `actionlint` reports nothing new. A `tapeout-<n>` release push still runs P&R on the candidate's commit, which reruns it from the tag (`docs/tapeout.md`).

## 8. Project-level documentation

- [x] 8.1 **[edit]** Update `README.md` (goal: a fabricable chip with the coprocessor; the thesis record under its own heading, pointing to the tag), `AGENTS.md` (overview, the repo-layout and command-reference rows that mention MMIO or the thesis plan) and `openspec/config.yaml`'s `context` (goal, no MMIO arm). Verify that `openspec validate --specs` still parses the config, and that `git grep -n -i "comparison arm" -- README.md AGENTS.md openspec/config.yaml` prints nothing.
  *Done.* "comparison arm" now appears only in the sentences that say the arm was removed. OpenSpec loads the new context.
- [x] 8.2 **[edit]** Update `docs/infra-plan.md`:
  - the ISA-integration section says the MMIO arm was removed (ADR-0006);
  - Phase 7 gets a dated note;
  - add a "Phase 20: Tapeout readiness" listing the gaps from `docs/tapeout.md` as open work: choose the period, close hold on the Hyperbus outputs, complete `final`, run full DRC;
  - Stage D notes that its acceptance stays a target, and that readiness requires zero.

  Verify with `openspec validate refocus-on-fabricable-chip --strict`.

  *Done.*

## Workflow follow-up

- On archive, delete `openspec/specs/sha3-evaluation/` and `openspec/specs/keccak-mmio-accelerator/` in the same commit (design D7). Check that no main spec still links them.
- Tell the owner of `fill-and-signoff-drc` that the readiness check reads its full-DRC summary, and that its waiver evidence rule is now part of the tapeout definition.
