# Tasks

Tags:

- **[edit]** Plain editing, checked with cheap local validation: `make ig-coproc-unit`, `make synth-coproc-block`, `openspec validate`, or a generator run on saved reports.
- **[long-run]** A synth or P&R dispatch on the VM (synth about 2.5 h, P&R more than 24 h), or the Xcelium bundle on the restricted VM, which the user runs by hand. Always ask the user first.

## 1. Preserve the R = 6 evidence (design D3, D6)

- [x] 1.1 **[edit]** Download the `pnr-reports` artifacts of `48740858196`, `48214832336` and `47901066235` (`gh run download <id> -n pnr-reports -D ../pnr-artifacts/<id>`) before they expire around 2027-01-10. Verify that each directory holds the logs and reports `sha3_ppa.py`'s `pnr_metrics()` reads: `report_metrics` at `grt`, the `dpl`/`cts` logs, and the status file.
  *Done 2026-12-22.* Saved under `../pnr-artifacts/<id>/`. Across the chain, the files `pnr_metrics()` reads are all present but split: `dpl` (log and report) only in `47901066235`, `cts`/`grt` in `48214832336` (and `47901066235`'s pre-resume copies), and only `final` plus a status of `skipped resume` for every earlier stage in `48740858196`. Task 6.2 therefore has to assemble the R = 6 side from the chain (`dpl` from `47901066235`, `cts` onward from `48214832336`), or task 6.4's fallback runs.
- [x] 1.2 **[edit]** Check that the R = 6 block results the report keeps are present locally: `target/ihp13/yosys/block/keccak_{cvxif,mmio}_r6/` with metrics and power JSONs. Copy them to `../pnr-artifacts/block-r6/`, because the R = 1 power re-run overwrites only `_r1`, but a clean checkout has neither. Verify with `ls` against the files `sha3_ppa.py` opens for R = 6.
  *Done 2026-12-22.* Both directories are copied to `../pnr-artifacts/block-r6/` (17 MB and 28 MB): `metrics.json`, `power*.json`, `power*.rpt`, `sta.rpt`, `yosys.log`, `reports/` and the netlists. The SAIFs (39 MB each) and `glsim_build/` are left out. The generator does not read them, and both can be regenerated from the kept netlists.

## 2. RTL and selection rule (design D1, D2)

- [x] 2.1 **[edit]** In `hw/iguana_pkg.sv`, set `KeccakRoundsPerCycle = 1` and rewrite its comment: the new rule, a pointer to this change and to ADR-0005. Verify that `make ig-coproc-unit` passes. It already covers R = 1 for both blocks, so this guards against regressions in the shared sources.
- [x] 2.2 **[edit]** In `scripts/sha3_ppa.py`:
  - replace `selected = max(eligible)` with the smallest-area eligible R;
  - update the module docstring, the "Selected" sentence (rule, floor, eligible values, reason) and the caveat text that assumes the largest R;
  - keep the exit when `iguana_pkg` disagrees, with both values in the message.

  Verify on the local block results: the generator selects R = 1 with `iguana_pkg` at 1. With the package temporarily at 6, it exits naming R = 6 and R = 1.
- [x] 2.3 **[edit]** Update `hw/coproc/README.md` (the `kperm` timing paragraph: the SoC now uses R = 1, `kperm` 25 cycles, permutation 24) and the R = 6 usage examples in `block-synth.mk`'s comments. Verify with `git grep -n "R = 6\|=6\b" -- hw target/ihp13/yosys`, which then hits only historical, dated statements.
- [x] 2.4 **[edit]** Write `docs/adr/adr-0005-keccak-one-round-per-cycle.md` in the format of ADR-0003/0004. It covers the decision, the evidence (block sweep, Stage C's worst path in the round XOR chain), the alternatives (keep R = 6, R = 2–4, split R per arm), and a "measured outcome" placeholder that task 6.3 fills. Link it from ADR-0003's consequences. Verify that the links resolve.
- [x] 2.5 **[edit]** Open the PR. Verify that the fast lane is green: `lint`, `sw`, `sim-unit`, `synth-coproc`, and `sim-soc`, which runs the SHA-3 KATs on the Verilator SoC at R = 1.

## 3. SoC cycle counts at R = 1 (design D5)

- [x] 3.1 **[edit]** Build the Xcelium bundle on the merged commit (`make ig-xrun-bundle`), and verify it with `target/xcelium/check-bundle.sh`.
  *Done 2026-12-22:* `newt-xrun-07990b4-dirty.tar.gz` (1.8 MB), with `check-bundle: OK` (574 files, 16 include dirs, 16 ELFs). The bundled `iguana_pkg.sv` has R = 1. "dirty" is only uncommitted Stage D files outside `hw/` and `sw/`.
  - `ig-hw-all` and `ig-sw-all` ran in `newt-eda:dev`. Built on macOS, the objects carry zstd LTO data, which the image's GCC cannot read.
  - The two vendor models were fetched on the host, because the image has no `wget`.
  - `ig-xrun-bundle` ran on the host, because the image's Bender 0.27.4 has no `flist-plus`; the host has 0.32.0. Worth a follow-up to the tooling image.
- 3.2 *Dropped (user decision, 2026-12-23: the next change removes the MMIO comparison arm, so every SoC-level figure is re-measured there). The run never started: the Europractice license server `5280@eplicense1.stfc.ac.uk` was down from 2026-12-22, and the waiting job was stopped.* **[long-run]** The user runs `./run.sh` on the restricted VM and copies the results archive back. Verify that every KAT passes for all implementations, and that the MANIFEST names the merged commit.
- 3.3 *Dropped with 3.2.* **[edit]** Regenerate `docs/results/sha3-ise.md`, `sha3-ise.csv`, `sha3-mmio-uncached.md` and `.csv` with `scripts/sha3_eval.py`. Verify that the configuration line says `RoundsPerCycle` = 1, and that the `ise-kperm` cached cycles per block are within the expected ~155 (proposal). Record the actual value. A large miss is investigated before continuing.

## 4. Block power at R = 1 (design D5)

- 4.1 *Dropped (user decision, 2026-12-23: the next change removes the MMIO comparison arm, so every SoC-level figure is re-measured there).* **[edit]** Set every `POWER_ARGS_*` in `block-synth.mk` (cvxif and mmio) from task 3.3's split-model fits, using the same procedure as task 5.5 of `sha3-cvxif-coprocessor`. Update the "Workloads at RoundsPerCycle" comment and the pacing notes in the headers of `tb_keccak_power.cpp` and `tb_keccak_mmio_power.cpp`. Verify that `make power-coproc-workloads BLOCK=keccak_cvxif ROUNDS_PER_CYCLE=1` and the same for `keccak_mmio` run with no `overran block_cycles` failure, 100 % annotation and PASS on the gate-level check.
- 4.2 *Dropped with 4.1.* **[edit]** Regenerate the block sections of `docs/results/sha3-ppa.md` (sweep, block power, energy per byte, MMIO block) at R = 1. Keep the R = 6 power and energy figures in a dated "earlier design point (R = 6)" subsection, fed from task 1.2's copy. Verify that the generator runs clean, and that every figure names its stage and corner (spec "Timing and power with a stated measurement stage").

## 5. SoC synthesis at R = 1

- [x] 5.1 **[long-run]** Dispatch the synth lane on the merged commit. Verify: 0 `CHECK` problems; both `YOSYS_KEEP_HIER_INST` selectors match exactly one instance; `i_keccak_cvxif` and `i_keccak_mmio` each roughly 0.25–0.35 mm², allowing for the known per-instance spread. Download `synth-reports` to `../pnr-artifacts/synth-<id>`.
  *Done 2026-12-22:* run `51061982290` on `07990b4`, success, saved to `../pnr-artifacts/synth-51061982290`.
  - SoC: 782,259 cells, 17,820,616 µm².
  - `i_keccak_cvxif`: 18,405 cells, 272,456 µm² (block 270,600). `i_keccak_mmio`: 19,319 cells, 278,908 µm² (block 273,396).
  - Each selector keeps exactly one instance.
  - The lane's gated CHECK passed. The early CHECK pass reports 671 problems, the same as the R = 6 run `37218328058`.
- 5.2 *Dropped (user decision, 2026-12-23: the next change removes the MMIO comparison arm, so every SoC-level figure is re-measured there).* **[edit]** Add the R = 1 both-arms SoC synthesis to `sha3-ppa.md` with `--soc-both`. The R = 6 tables stay, dated. Verify that the whole-SoC delta against `synth-baseline.json` is reported with the ABC noise band.

## 6. SoC P&R: R = 6 against R = 1 (design D3)

- [x] 6.1 **[edit]** Run `git diff ee43c26..<merged commit> -- target/ihp13 hw Bender.yml Bender.lock`, and classify each hunk as behaviour-relevant or not (R itself, docs, generators, post-P&R finishing scripts). Record the result in the change's notes. Any behaviour-relevant hunk means the R = 6 chain is not comparable, and task 6.4 runs.
  *Done 2026-12-22: the chain is not comparable, so task 6.4 runs.*
  - `ee43c26..15419c0` is clean for P&R. It changes only the KLayout fill and DRC scripts, the signoff-lane busy check in `pnr.yml`, GNU `time` in the image, docs, and R itself.
  - The chain, though, is deeper than `48740858196`'s three runs. `47901066235` (`de006ef`, `gpl`/`dpl`) resumed its floorplan and `pre_place` from `46972497796` (`afcaac1`). That run also resumed its floorplan, so no downloaded run has `pnr_floorplan.log` and its `Die:` line.
  - `afcaac1..de006ef` changes `basilisk.sdc` (+12 lines), `cts.tcl` and `common.tcl`. The SDC is behaviour-relevant for timing, and the stages of one side of the comparison would have run on different SDCs.
  - `de006ef..ee43c26` only adds opt-in `grt` options (off when unset) and route patches applied in `final`. The patches are specific to the R = 6 layout and only warn on another one.
  - Saved anyway: `46972497796`'s `pnr-reports` (they expire 2027-01-01) under `../pnr-artifacts/`.
- [x] 6.2 **[edit]** Add `--pnr-prev DIR --pnr-prev-run-id N` to `sha3_ppa.py`. It emits the "SoC P&R: R = 6 against R = 1" section by reusing `pnr_comparable()` and the flow-settings comparison, with the CTS clustering exponent added to the compared settings. Rows: WNS/TNS per stage, worst path endpoints and whether each lies in `i_keccak_cvxif`/`i_keccak_mmio`, `grt` overflow and wirelength, and the routed outcome. Each side's R is stated in the section: the new run's from `iguana_pkg`, the earlier run's from a `--pnr-prev-rounds N` argument, and the generator refuses equal values. Verify on copies of task 1.1's artifacts: with one side's die line edited, it fails naming the die; with one side's `drt` budget edited, it fails naming that setting; with `--pnr-prev-rounds 1`, it fails on equal R. These are the rejection paths the spec scenarios require.
  *Done 2026-12-22.* `pnr_design_point_comparable()` reuses `pnr_comparable()` with per-side labels. The compared settings now also cover the CTS clustering exponent (the kept `cts-build` row) and `grt`'s `-critical_nets_percentage`/`-resistance_aware`. `pnr_metrics()` gains `grt` overflow, read from the `Total` row. `--pnr` now needs `--pnr-ref` or `--pnr-prev`, so this section can be generated before the reference requote. Tested on scratchpad fixtures (the chain merged, with a hand-written `Die:` line): the happy path reproduces the R = 6 figures (−11.67 ns at `grt`, 8,068 overflow edges, worst path in `i_keccak_cvxif`), and equal R, die, `drt` budget and a missing `--pnr-prev-rounds` each fail, naming the item. The arms-against-reference section still generates.
- [x] 6.3 **[long-run]** Dispatch the P&R lane on the merged commit, unchained, through `final`, with `cts_clustering_exponent=2` and `drt_end_iter=64` (the R = 6 chain's inputs). Verify that placement is legal after `dpl` and `cts`, and that the die is 7,478 × 6,538 µm. Download `pnr-reports` to `../pnr-artifacts/<id>`.
  *Done 2026-12-23, through `drt`; `final` did not run.* Run `51096248599` on `07990b4`, saved to `../pnr-artifacts/51096248599`.
  - Placement legal after `dpl` and `cts`; core area 40,294,114 µm², as on the R = 6 runs.
  - WNS / TNS: `dpl` −0.87 / −161 ns, `cts` −3.49 / −28,668 ns, `grt` −10.59 / −64,216 ns.
  - `grt` worst path: CVA6's D-cache write buffer (`i_wt_dcache_wbuffer.tx_stat_q_24__reg`) to a perf counter (`generic_counter_q_191__reg`); no cell in `i_keccak_cvxif` or `i_keccak_mmio`.
  - `grt` overflow 4,102 edges, wirelength 147.4 m (R = 6 chain, `48214832336`: 8,068 edges, 151.4 m).
  - `drt` reached 0 violations at iteration 27, but zipping its checkpoint failed with "No space left on device", so `final`, the GDS and DRC were skipped. The VM disk was cleaned on 2026-12-23 (50 GB of stale `pnr-restore` copies, 31 GB of old images).
  - Against the R = 6 chain (not like-for-like, task 6.1): `grt` WNS 1.08 ns better, within the flow's 1–4 ns placement noise. The attributable effect is that the worst path left the Keccak blocks.
- 6.4 *Dropped (user decision, 2026-12-23: the next change removes the MMIO comparison arm, so every SoC-level figure is re-measured there). ADR-0005's measured outcome is filled from 6.3 and the R = 6 chain instead, marked as not like-for-like.* **[long-run]** on a throwaway branch from the merged commit, with `KeccakRoundsPerCycle = 6`, dispatch the same P&R. Verify the same as 6.3. Then generate `sha3-ppa.md` with `--pnr` (6.3) and `--pnr-prev` (this run, `--pnr-prev-rounds 6`), and no `--pnr-ref`. Verify that the generator accepts the pair, and that the energy section's achieved period names 6.3's run, its stage and its repair status. Fill ADR-0005's measured outcome.

## 7. Arms against reference (design D4)

Dropped (user decision, 2026-12-22): no requote. The 2026-10 pair is carried by task 8.1 as dated text.

## 8. Thesis-facing docs

- 8.1 *Dropped (user decision, 2026-12-23: the next change removes the MMIO comparison arm, so every SoC-level figure is re-measured there); that change rewrites the evaluation.* **[edit]** Update `docs/results/sha3-evaluation.md`:
  - "What was built": R = 1, `kperm` 25 cycles;
  - "Design space": the new rule and the R = 6 → R = 1 SoC result;
  - "Area" and "Timing" with the R = 1 figures;
  - the crossover and speedup numbers from task 3.3;
  - the 2026-10 arms-against-reference P&R figures (runs `40081935481` / `40177828976`), copied from the current `sha3-ppa.md` into a dated "earlier design point and flow (R = 6, old pad ring)" paragraph, since the regenerated report no longer has that section (design D4). The paragraph says that there is no current-flow reference at R = 1.

  Verify that every number in it matches a generated report. The doc's own rule is that the generated report wins.
- 8.2 *Dropped with 8.1.* **[edit]** Update `docs/infra-plan.md`:
  - close the "Choose R from placed timing" follow-up with the measured result;
  - in Phase 7, change "R = 6 selected" to a dated history and point to this change;
  - in Phase 19 Stage D, note that fill and full DRC retarget to task 6.3's DEF.

  Verify with `openspec validate keccak-one-round-per-cycle --strict`.

## Workflow follow-up

- Tell the owner of `fill-and-signoff-drc` that Stage D's input GDS changes to task 6.3's run.
- Sync the `sha3-evaluation` delta and archive the change once every task is checked or dropped.
