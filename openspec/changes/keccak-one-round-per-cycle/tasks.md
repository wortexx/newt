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

- [ ] 3.1 **[edit]** Build the Xcelium bundle on the merged commit (`make ig-xrun-bundle`), and verify it with `target/xcelium/check-bundle.sh`.
- [ ] 3.2 **[long-run]** The user runs `./run.sh` on the restricted VM and copies the results archive back. Verify that every KAT passes for all implementations, and that the MANIFEST names the merged commit.
- [ ] 3.3 **[edit]** Regenerate `docs/results/sha3-ise.md`, `sha3-ise.csv`, `sha3-mmio-uncached.md` and `.csv` with `scripts/sha3_eval.py`. Verify that the configuration line says `RoundsPerCycle` = 1, and that the `ise-kperm` cached cycles per block are within the expected ~155 (proposal). Record the actual value. A large miss is investigated before continuing.

## 4. Block power at R = 1 (design D5)

- [ ] 4.1 **[edit]** Set every `POWER_ARGS_*` in `block-synth.mk` (cvxif and mmio) from task 3.3's split-model fits, using the same procedure as task 5.5 of `sha3-cvxif-coprocessor`. Update the "Workloads at RoundsPerCycle" comment and the pacing notes in the headers of `tb_keccak_power.cpp` and `tb_keccak_mmio_power.cpp`. Verify that `make power-coproc-workloads BLOCK=keccak_cvxif ROUNDS_PER_CYCLE=1` and the same for `keccak_mmio` run with no `overran block_cycles` failure, 100 % annotation and PASS on the gate-level check.
- [ ] 4.2 **[edit]** Regenerate the block sections of `docs/results/sha3-ppa.md` (sweep, block power, energy per byte, MMIO block) at R = 1. Keep the R = 6 power and energy figures in a dated "earlier design point (R = 6)" subsection, fed from task 1.2's copy. Verify that the generator runs clean, and that every figure names its stage and corner (spec "Timing and power with a stated measurement stage").

## 5. SoC synthesis at R = 1

- [ ] 5.1 **[long-run]** Dispatch the synth lane on the merged commit. Verify: 0 `CHECK` problems; both `YOSYS_KEEP_HIER_INST` selectors match exactly one instance; `i_keccak_cvxif` and `i_keccak_mmio` each roughly 0.25–0.35 mm², allowing for the known per-instance spread. Download `synth-reports` to `../pnr-artifacts/synth-<id>`.
- [ ] 5.2 **[edit]** Add the R = 1 both-arms SoC synthesis to `sha3-ppa.md` with `--soc-both`. The R = 6 tables stay, dated. Verify that the whole-SoC delta against `synth-baseline.json` is reported with the ABC noise band.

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
- [ ] 6.3 **[long-run]** Dispatch the P&R lane on the merged commit, unchained, through `final`, with `cts_clustering_exponent=2` and `drt_end_iter=64` (the R = 6 chain's inputs). Verify that placement is legal after `dpl` and `cts`, and that the die is 7,478 × 6,538 µm. Download `pnr-reports`. Generate the section against task 1.1's artifacts. Then fill ADR-0005's measured outcome and verify that the generator accepted the pair.
- [ ] 6.4 **[long-run]** *Only if task 6.1 or the generator rejects the R = 6 chain:* on a throwaway branch from the merged commit, with `KeccakRoundsPerCycle = 6`, dispatch the same P&R. Verify the same as 6.3, then generate the section from this pair.

## 7. Arms against reference at R = 1 (design D4)

- [ ] 7.1 **[edit]** Rebase `pnr-reference-no-arms` onto the merged commit. Verify that its diff against it is still the same four files, and that `make pickle-all` elaborates with no `keccak_` module.
- [ ] 7.2 **[long-run]** Dispatch the reference's P&R with the same inputs as task 6.3. Verify that placement is legal and the die is the same as 6.3's. Its synthesized netlist matches the earlier pre-coprocessor reference within the ABC noise band, or the deviation is recorded.
- [ ] 7.3 **[edit]** Regenerate the "SoC place and route" section with `--pnr` (task 6.3) and `--pnr-ref` (task 7.2). Move the 2026-10 pair (`40081935481` / `40177828976`) under "earlier flow settings", dated. Update the energy section's achieved period from this pair. Verify that the generator runs clean, and that the period text names its stage and repair status.

## 8. Thesis-facing docs

- [ ] 8.1 **[edit]** Update `docs/results/sha3-evaluation.md`:
  - "What was built": R = 1, `kperm` 25 cycles;
  - "Design space": the new rule and the R = 6 → R = 1 SoC result;
  - "Area" and "Timing" with the R = 1 figures;
  - the crossover and speedup numbers from task 3.3.

  Verify that every number in it matches a generated report. The doc's own rule is that the generated report wins.
- [ ] 8.2 **[edit]** Update `docs/infra-plan.md`:
  - close the "Choose R from placed timing" follow-up with the measured result;
  - in Phase 7, change "R = 6 selected" to a dated history and point to this change;
  - in Phase 19 Stage D, note that fill and full DRC retarget to task 6.3's DEF.

  Verify with `openspec validate keccak-one-round-per-cycle --strict`.

## Workflow follow-up

- Tell the owner of `fill-and-signoff-drc` that Stage D's input GDS changes to task 6.3's run.
- Sync the `sha3-evaluation` delta and archive the change once every task is checked.
