# Tasks

Cost legend:

- **[edit]** plain editing, no EDA tools.
- **[eda]** needs `newt-eda`/KLayout locally, minutes.
- **[long]** a long local run (hours).
- **[lane]** a P&R lane run on the VM.

No task needs synthesis or a new P&R run. Validation uses run `45365266924`'s DEF (`target/ihp13/openroad/out/ci-45365266924/def/basilisk.final.def`) and Stage A's GDS streamed from it with `make gds`. The completion gate is task 4.4, the DRC summary of that sealed GDS against the probe baseline.

## 1. KLayout tech and the Python package

- [x] 1.1 **[edit]** In `target/ihp13/klayout/klayout.mk`, add `IHP_KLAYOUT_REV := e73adb4045731ddec21634146d536380057f6a26` (IHP-Open-PDK `main`, 2026-11-10) and the `drc-tech` target (design D1). It does a sparse `--depth 1 --filter=blob:none` fetch of `versions.txt` and `ihp-sg13g2/libs.tech/klayout` without `**/testing/` and `sg13g2_tests/`. It then fetches `pycell4klayout-api` at the tree's gitlink, then writes a stamp. Ignore `target/ihp13/klayout/klayout-tech/` (done in a new `target/ihp13/klayout/.gitignore`, so the root `.gitignore` stays untouched; the fetch logic is `scripts/fetch_klayout_tech.sh`). Verify: `make drc-tech` from clean gives `run_drc.py`, `rule_decks/`, `sealring_code.py` and `cni/`, and `git -C … rev-parse HEAD` equals the pin. A second run exits 0 with networking off (`docker run --network none`). The PDK submodule's `git submodule status` is unchanged. **Done 2026-11-27:** 5 s, 9.0 MB; offline rerun in the image prints "up to date"; a stale stamp refetches; submodule still `4fdc719`.
  **Moved before commit:** the fetched tech is in `target/ihp13/klayout/klayout-tech/`, ignored by `target/ihp13/klayout/.gitignore`. It is not under `target/ihp13/pdk/`, because a new `.gitignore` there changes that tree's hash, which is an input to the P&R lane's synth cache key.
- [x] 1.2 **[edit]** Add `klayout==0.30.5` to `docker/all/requirements.txt`. In `docker/smoke-test.sh`, check that `python3 -c 'import klayout; print(klayout.__version__)'` equals the binary's version, and that `python3` with `klayout.db` reads the probe GDS's top cell. Verify: the `all` stage builds locally (`--load`), and `smoke-test.sh` passes in it. **Done:** built on stub stage images (`/build` empty: five full `:dev` copies filled the local Docker disk), so the local smoke test checks KLayout and Python only. All of them pass: `klayout version is 0.30.5`, `python3 klayout package is 0.30.5`, `python3 klayout.db reads the probe GDS`, and the existing module imports. The full smoke test runs in the PR's image build.
- [x] 1.3 **[eda]** In the image from 1.2, run `run_drc.py --help` from the fetched tech. Run its version check (`klayout -b -v` ≥ `versions.txt`'s 0.30.5) and a `--minimum_drc --no_density` run on one of IHP's small unit test GDS files (fetched separately, outside the sparse set). Verify: exit 0 and a `.lyrdb` written. This proves the sparse layout satisfies the runner's relative paths. **Done:** `metal1.gds` from the unit tests, 40 s, version check passed, `.lyrdb` written. Exit 1, because that test layout carries deliberate `M1.a`/`M1.b`/`M1Fil.c` violations: `run_drc.py` exits 1 whenever it finds anything, so `make drc` takes its result from `drc_summary.py`, not from the runner's exit code.

## 2. Seal ring

- [x] 2.1 **[edit]** Write `target/ihp13/klayout/scripts/seal_ring.py` (design D2). It uses `-rd` inputs `tech_dir`, `width`, `height` and `output`, loads `sg13_tech.py` and `ihp/sealring_code.py` through `cni` with no PCell registry, and has no labels or slits. Include the SHL header and a croc attribution comment. Verify, with **[eda]**: on a 1,000 × 1,000 µm request it writes a GDS whose outer box is 1,000 × 1,000 µm, drawn on the seal-ring layers that `sg13g2.lyp` names. **Done:** bbox (0,0;1000,1000) with `EdgeSeal.boundary` 39/4 on the outer box, `EdgeSeal`, `Passiv`, `Activ`, `pSD`, `Cont`, Metal1-TopMetal2 and vias 25-35 µm inside, plus the PCell's `TEXT` label with its PDK commit (`git rev-parse` in the tech checkout, made safe for containers in `scripts/seal.sh`).
- [x] 2.2 **[edit]** Write `target/ihp13/klayout/scripts/merge_seal.py`. It creates `iguana_chip_sealed` with `iguana_chip` at `(m, m)` and the ring at the origin, and writes gzipped output. It fails if the chip GDS has no single top `iguana_chip`. Verify, with **[eda]**: on a small test GDS the sealed top holds exactly two instances, and the chip's per-cell shape counts are unchanged. **Done:** `iguana_chip` at `r0 42000,42000` and `sealring_top` at the origin; a chip GDS whose top isn't `iguana_chip` exits 1 with the reason. Found on the way: `klayout -b` swallows `sys.exit("text")` (exit 0, no message), so both scripts print to stderr and `sys.exit(1)`. `merge_seal.py` takes `dx`/`dy` (margin minus die origin) instead of the margin, and the die-area parsing lives in `scripts/seal.sh`.
- [x] 2.3 **[edit]** Add the `seal` target to `klayout.mk`. It depends on `drc-tech`, and has `SEAL_MARGIN ?= 42`, `DIEAREA` read from `GDS_DEF`, outputs `out/seal_ring.gds.gz`, `out/basilisk.sealed.gds.gz` and `out/basilisk.seal.log`, and an error naming a missing input. Verify: `make -n seal` shows the commands. `make seal` with no `basilisk.gds.gz` exits non-zero naming it (spec "No streamed GDS"). **Done.**
- [x] 2.4 **[eda]** Run `make gds seal` on run `45365266924`'s DEF. Verify (spec "Seal the flow's own GDS", "Ring follows the die"):
  - the top is `iguana_chip_sealed`;
  - the ring box is 7,682 × 6,742 µm, (7,598 + 84) × (6,658 + 84);
  - the die box sits at (42, 42);
  - `compare_gds.py` (Stage A scratch) shows `iguana_chip`'s subtree identical to Stage A's GDS.
  Record time and peak memory. **Done 2026-11-27:**
  - top `iguana_chip_sealed`; ring bbox (0,0;7682,6742) µm; `iguana_chip` at (42, 42) µm;
  - all 580 cells of Stage A's GDS identical in shapes and instances; the only additions are `iguana_chip_sealed` and `sealring_top` (Activ, pSD, Cont, Metal1-TopMetal2 and vias, EdgeSeal, Passiv, 2 TEXT labels);
  - 11 min 12 s and 3.9 GiB peak under amd64 emulation on an M3 Max; the sealed GDS is 3 KB larger (209.7 MB gz).

## 3. Minimal DRC and waivers

- [x] 3.1 **[edit]** Write `target/ihp13/klayout/drc-waivers.yaml` (design D4): SRAM `RM_IHPSG13_1P_*_c2_bm_bist`: `Cnt.a`; `delay_line_D4_O1_6P000`: `Pas.a`, `Pas.b`, `M2.a`, `forbidden.PEmWind`. Give each entry its reason and evidence (`docs/infra-plan.md` Phase 11, runs `44708127322` and `45365266924`). Verify: the YAML parses, and each entry has rule, cell pattern, reason and evidence. **Done:** the new deck spells the last rule `forbidden.pemwind` (the old one `forbidden.PEmWind`); the list uses the report's spelling, and `drc_summary.py` checks every entry for all four keys. The SRAM `Cnt.a` entry was dropped when FEOL went off (3.4, design D3).
- [x] 3.2 **[edit]** Write `target/ihp13/klayout/scripts/drc_summary.py` (`python3`, `klayout.db` + `klayout.rdb`, design D4). It classifies items by cell context, with a box fallback for top-level items, and writes `drc-summary.txt`:
  - per-rule total, waived and not-waived counts;
  - the first 20 not-waived locations per rule;
  - unused waiver entries;
  - a final `non-waived: N` line.
  It exits 1 on non-waived items or on unknown rule names. Verify, with **[eda]**, on hand-made `.lyrdb` files:
  - a `Cnt.a` item in an SRAM cell is waived;
  - a `Cnt.a` item in a standard cell is not;
  - an `M2.b` item in the top cell is not;
  - a waiver naming `NoSuch.a` makes it exit 1.
  These match the spec scenarios "A waived rule outside its macro" and "Waiver list and report disagree". **Done** (hand-made GDS and `.lyrdb`): the `Cnt.a` items in the SRAM sub-cell and in the top cell inside the SRAM box are waived; `Cnt.a` in `sg13g2_inv_1`, `Cnt.a` in the top cell outside it, and `M2.b` in the top cell are not, so exit 1 with `non-waived: 3`. `NoSuch.a` is reported as unknown (exit 1), a report with only waived items exits 0, and a missing GDS exits 2 (a crash is never 1).
- [x] 3.3 **[edit]** Add the `drc` target to `klayout.mk` (design D3). It runs `run_drc.py --minimum_drc --no_density --run_mode=deep --mp=$(DRC_JOBS)` (`DRC_JOBS ?= 4`) on `out/basilisk.sealed.gds.gz`, top `iguana_chip_sealed`, run dir `out/drc-minimal`. Then it runs `drc_summary.py`, and the exit status follows the summary. Verify: `make -n drc` shows both commands, and `make drc` without a sealed GDS exits non-zero naming it. **Done:** the run lives in `scripts/drc.sh`. It ignores `run_drc.py`'s exit status (1 for any item), fails with 2 if a parallel worker logged "generated an exception" (croc's guard) or there isn't exactly one `.lyrdb` (`_main` with one job, merged `_full` with more), then exits with the summary's status. End to end on the 1 mm test chip with its seal ring (`--mp=2`): the merged `_full.lyrdb` held 0 items, so `non-waived: 0` and exit 0. IHP's seal ring passes the minimum rules on its own. In parallel mode the runner starts one KLayout process per rule table (about 30), each loading the whole layout: 47 min wall for this tiny layout under emulation, with other runs in parallel. For the die, `DRC_JOBS=1` (one process for all tables) may beat more jobs; 3.4 measures it.
- [x] 3.4 **[long]** Measure first (design Risks): run `make drc` locally on the sealed GDS from 2.4 with `DRC_JOBS=1` under `/usr/bin/time -v`. Record wall time, peak memory and per-table times. If it doesn't finish within about 12 h or exceeds the machine, stop and use design Risks' tiling fallback. Pause and report before building that. Verify: numbers recorded in this file.
  **FEOL on (first plan), no result:**
  - Locally (amd64 emulation, 6 CPUs, 19.5 GiB Docker VM) it was OOM-killed at 18.7 GiB after 1 h 57 min, in the contact derivations.
  - On the lane VM (E16ds_v5, scratch run `46058519828`, branch `drc-measure-scratch`), loading the 323 M polygons plus the FEOL derivations took 25 min, peaking at 24 GB. The deck's full-chip connectivity setup for the n-well net rules then logged nothing for 23.5 h at a flat 24 GB (cgroup peak 27.2 GiB), until the 24 h job timeout cancelled it.
  - Decision (user, 2026-11-29): `--no_feol`, as in croc; design D3 updated, and the SRAM `Cnt.a` waiver dropped.
  **Done, FEOL off** (lane VM, scratch run `46195719904`, one job, the `:dev` image with `klayout==0.30.5` installed by pip):
  - Stream and seal from the DEF artifact took under 5 min natively.
  - `run_drc.py` took 4,122 s (68.7 min): load 5 min (323,328,386 polygons); the shared derivations 18.5 min; the Metal1 table 17 min; the Metaln table 17 min; vias, TopMetal, pin and forbidden tables plus the report 11 min.
  - Peak: the largest KLayout process reached 29.5 GB RSS, and the job container's cgroup peak was 32.1 GiB.

## 4. Gate: compare with the probe baseline

- [x] 4.1 **[eda]** Read 3.4's `drc-summary.txt`. Verify (spec "Only shipped IP items", "Compare with the probe"):
  - non-waived 0;
  - `Pas.a`, `Pas.b`, `M2.a` and `forbidden.pemwind` found in the delay line;
  - no other rule with items.
  If other rules have items, classify each like Phase 11's table (IP as shipped vs flow). Then pause: report them and the proposed waiver or issue before changing the waiver list.
  **Done** (run `46195719904`'s `drc-summary.txt`): `non-waived: 0`. Only four rules have items, and every item is in `delay_line_D4_O1_6P000`: `Pas.b` 2,429, `Pas.a` 611, `forbidden.pemwind` 62, `M2.a` 2. No waiver went unused, and no unknown rules.
- [x] 4.2 **[edit]** Record the deep-mode item counts next to the probe's flat counts in `docs/infra-plan.md` Stage B, with an explanation of why they differ (deep mode reports per cell, not per placement).
  **Done:** the table is in the Stage B section. The explanation names the causes (deep vs flat tiles, decks two years apart) but doesn't trace which one moves each count. `Pas.b` rises (902 → 2,429) while the others fall, so per-cell reporting alone doesn't explain it.

## 5. Lane

- [x] 5.1 **[edit]** In `.github/workflows/pnr.yml`, after "Stream GDS", add "Seal + DRC" (`if: always()` and the GDS exists, `continue-on-error: true`, timeout from 3.4 with margin, `DRC_JOBS` from 3.4/5.3). Also add "Upload DRC": artifact `basilisk-pnr-drc` with the sealed GDS, `.lyrdb`, summary and logs, 30 days, `compression-level: 0`, `if-no-files-found: ignore`. Extend `gds_summary.sh` (or add `drc_summary.sh`) for the summary line: non-waived count, first rules, or "skipped: no GDS" / "failed: …". If 3.4 exceeds the design D5 thresholds (≈ 3 h or ≈ 100 GiB), do it as a separate needs-gated job instead. Verify: actionlint is clean, and the summary script prints the right line for: a summary with 0, a summary with N, no GDS, and a failed run.
  **Done:** the step runs in the `pnr` job, well inside the D5 limits, with `DRC_JOBS=1` and a 120 min timeout (3.4 measured 74 min for stream, seal and DRC). The summary line comes from `scripts/drc_summary_line.sh`, checked in all five cases. actionlint (latest) is clean.
- [x] 5.2 **[edit]** Docs:
  - `docs/pnr-pipeline.md`: a "Seal ring and minimal DRC" section with commands, inputs, the waiver list, outputs and cost.
  - `docs/infra-plan.md` Phase 19 Stage B: tick items, record the pin, the measurements, and why FEOL is off as in croc (design D3; a full FEOL check is open).
  - `AGENTS.md`: the command reference lists `make drc-tech seal drc`.
  - Issue #118 (Stage C): a line that the seal ring's inner edge must be rechecked against real pads.
  Verify: the markdown lint used for the docs is clean.
  **Done:** `docs/pnr-pipeline.md` has a "Seal ring and minimal DRC" section, infra-plan Stage B is ticked with the measurements and the probe table, AGENTS.md lists `make drc-tech seal drc`, and #118 has the comment about rechecking the seal ring. The repo runs no markdown lint (none in CI, no config). From the repo root, `make -n drc-tech seal drc` resolves; `seal` now strips `KLAYOUT`, because `tools.mk`'s value carries trailing spaces.
- [x] 5.3 **[lane]** After merge and the `:dev` rebuild, the next routed P&R run on `main` publishes `basilisk-pnr-drc` with non-waived 0. Piggyback on a run dispatched for other reasons, or resume `45365266924` from `drt` with `PNR_STOP_AFTER=final` if needed before archiving. Verify: the artifact downloads, the summary line is present, and the VM's DRC time and memory are recorded in `docs/infra-plan.md`.
  **Done** (run `46252503144` on `main` at `488186b`, a fresh synth + P&R of 16.5 h): "Seal + minimal DRC" took 77 min, inside its 120 min timeout. `run_drc.py` took 4,510 s; the seal ring is 7,682 × 6,742 µm with the chip at (42, 42). `basilisk-pnr-drc` (210.7 MB) downloads, and its `drc-summary.txt` shows `non-waived: 0` with the same four delay-line rules and counts as 3.4 (Pas.b 2,429, Pas.a 611, forbidden.pemwind 62, M2.a 2). `drc_summary_line.sh` on the artifact prints the success line the summary carries. Recorded in `docs/infra-plan.md` Stage B.
