# Design

## Context

See proposal.md (Why). The current state:

- **Stage A** (`stream-final-gds`, #114) writes `target/ihp13/klayout/out/basilisk.gds.gz` with top cell `iguana_chip`. The command is `make gds` in `target/ihp13/klayout/klayout.mk`. The image has KLayout 0.30.5, the version IHP-Open-PDK pins in `versions.txt`. The pad ring streams empty: 12 cells, 1,962 instances.
- **The PDK pin** is a git submodule, `target/ihp13/pdk/ihp-sg13g2` at `4fdc719` (2024-02). It is initialized by `iguana.mk` with `git submodule update --init --recursive`. Its `libs.tech/klayout` has only the old `tech/drc/sg13g2.lydrc` and no seal-ring PCell (`sg13g2_pycell_lib/ihp` has no `sealring_code.py`).
- **Current IHP-Open-PDK** (`main` `e73adb4`, 2026-11-10) has the following:
  - `libs.tech/klayout/tech/drc/run_drc.py`, with `rule_decks/` and the main `ihp-sg13g2.drc`.
  - `python/sg13g2_pycell_lib/ihp/sealring_code.py` and `tech/scripts/sealring.py`.
  - `run_drc.py`:
    - imports `klayout.db` (the pip package) to read the GDS's top cells;
    - reads `versions.txt` five directories up and fails if `klayout -b -v` is older;
    - takes `--minimum_drc` (`--precheck_drc` is now a deprecated alias), `--no_density`, `--mp`, and `--run_mode deep|flat`;
    - starts one `klayout -b` per table group.
  - The deck has a `tiling` mode (500 µm tiles, 30 µm borders), but `run_drc.py` doesn't offer it.
  - `sealring_code.py` needs `cni` from the `pycell4klayout-api` submodule (gitlink `9373e63`).
  - The repo is 527 MB, with submodules for openems, palace, digital and pycell.
- **Croc** pins the full IHP-Open-PDK as a submodule. Its `generate_seal_ring.py` loads `sealring_code.py` with `cni` directly, without KLayout's PCell registry or `-n sg13g2`. Its seal ring is die + 42 µm per side, merged by `merge_sealring.py` (new top cell holding the chip at `(42, 42)` and the ring at the origin). Croc's minimal DRC is `run_drc.py --precheck_drc --no_feol --no_recommended --no_offgrid --no_density --disable_extra_rules`.
- **The probe baseline** (2026-11-24/25, reproduced on Stage A's GDS on 2026-11-27) is the following. In flat mode with 1 mm tiles, it ran 7 h 19 m with a 14.8 GB peak per tile. It found 1,185,934 non-density items in 5 rules: `Cnt.a` (SRAM), plus `Pas.a`, `Pas.b`, `M2.a` and `forbidden.PEmWind` (delay line). Its merge (`drc-stream-final-gds/gen/merge2.py`, scratch) tagged items by macro bounding box.
- **The P&R VM** is an E16ds_v5 (16 vCPU, 128 GiB), and the `pnr` job runs in `newt-eda:dev`.

## Goals / Non-Goals

**Goals:**

- Seal and DRC are committed, parameterized flow steps that run the same way locally and in the lane, from Stage A's GDS.
- The DRC result is a pass/fail against an explicit waiver list, not a count someone compares by hand.

**Non-Goals:**

- Fill, density rules, antenna and the full rule set (Stage D).
- The IO ring's geometry (Stage C). The empty pad cells stay empty, and DRC simply sees nothing there.
- LVS.
- Moving the PDK submodule, or taking any LEF, Liberty or GDS view from the newer commit.
- Bondpads and the logo (Stage E).

## Decisions

### D1. Sparse, pinned fetch into a git-ignored directory, not a second submodule

`make drc-tech` creates `target/ihp13/klayout/klayout-tech/`:

1. `git init`, then add `IHP-GmbH/IHP-Open-PDK` as the remote.
2. Fetch the pinned commit with `--depth 1 --filter=blob:none`.
3. Check out a sparse set of paths: `versions.txt` and `ihp-sg13g2/libs.tech/klayout/`, excluding `**/testing/` and `sg13g2_tests/`.
4. Clone `pycell4klayout-api` at the gitlink commit recorded in that tree, shallow, into its submodule path.

The pin is `IHP_KLAYOUT_REV := e73adb4045731ddec21634146d536380057f6a26` in `klayout.mk`. A stamp file records the fetched revisions. On a rerun:

- If the stamp matches the pin, the target exits 0 with no network access.
- If it doesn't, the target refetches, then checks that `git rev-parse HEAD` equals the pin.

The fetch is about 4 MB of blobs without the test data. The directory layout mirrors the repo, so `run_drc.py`'s `parents[5] / "versions.txt"` and `../../python/...` lookups work unchanged.

Alternatives:

- **A second submodule.** `iguana.mk`'s `--init --recursive` would clone the full 527 MB repo plus openems, palace and digital in every lane that runs `ig-hw-all`, including the GitHub-hosted fast lane.
- **Bake it into `newt-eda`.** The PDK files then ship with the image instead of the flow repo. Moving the pin would need an image rebuild, and the pin wouldn't appear in the flow diff that it affects.
- **A tarball with a SHA-256 manifest (croc's former `pdk_manifest.csv`).** The commit SHA already authenticates the tree, so a manifest adds bookkeeping and no assurance.

### D2. Seal ring from `sealring_code.py` through `cni`, croc-style

`scripts/seal_ring.py` (pya, `klayout -b`):

- Puts the fetched `libs.tech/klayout/python` and `pycell4klayout-api/source/python` on `sys.path`.
- Loads `sg13_tech.py` and `ihp/sealring_code.py` under a private package name, as croc does.
- Builds `sealring` with `Tech.get("SG13_dev")`, with `l`/`w` taken from the outer size minus `2 × sealring_complete_edgeBox`, and no labels or slits.
- Writes `out/seal_ring.gds.gz`.

`scripts/merge_seal.py` then:

- Reads the chip and ring GDS.
- Creates `iguana_chip_sealed` holding `iguana_chip` at `(m, m)` and the ring at the origin.
- Writes `basilisk.sealed.gds.gz`. The chip's cells are not touched, so Stage A's guarantees hold inside the sealed GDS.

The outer size is the DEF `DIEAREA` plus `2m`, with `SEAL_MARGIN ?= 42` (µm, croc's value). `DIEAREA` is read from the DEF text, a single line near the top. The GDS bounding box isn't used, because geometry can sit on the die edge. For run `45365266924` this gives 7,682 × 6,742 µm.

Alternatives:

- **IHP's `tech/scripts/sealring.py`.** It needs the PCell library registered (`-n sg13g2`, `KLAYOUT_PATH` set and autorun macros), which brings the whole tech's macros into a batch run.
- **A newt-drawn ring.** Hand-drawing it would duplicate IHP's layer stack and slit rules.

### D3. Minimal DRC = `--minimum_drc --no_density --no_feol`, as in croc

`make drc` runs `python3 $(IHP_KLAYOUT)/tech/drc/run_drc.py --path=… --topcell=iguana_chip_sealed --run_dir=out/drc-minimal --minimum_drc --no_density --no_feol --run_mode=deep --mp=$(DRC_JOBS)`. `--minimum_drc` already implies no extra rules, no offgrid and no angle checks, and runs no antenna. The forbidden-layer rules run regardless of `--no_feol`.

FEOL is off, as in croc. The first plan kept it, because the FEOL rules (`Cnt.a`/`Cnt.b`/`Act.b`) caught the flow's own delay-line grid bug (#104). Task 3.4 measured what that costs on the full die:

- With FEOL on, the deck always builds full-chip connectivity, well through TopMetal2, for the n-well and NBuLay net rules (`NW.b`, `NW.b1`, `NBL.d`). On run `45365266924`'s sealed GDS (323 M polygons), deep mode, one job on the lane VM (16 vCPU), loading and the FEOL derivations took 25 min. The connectivity setup then ran 23.5 h at a flat 24 GB without finishing, and the 24 h job timeout cancelled it (run `46058519828`).
- Locally, under emulation with a 19.5 GiB Docker VM, the same run was OOM-killed at 18.7 GiB.

What is lost: FEOL checks on the design's own geometry, including the class of bug #104 was, and the SRAM `Cnt.a` waiver, which has nothing left to waive. A full FEOL check of the die is left to a tiled run like the 2026-11-24/25 probe, which ran FEOL, or to Stage D's full rule set. Neither is part of this change.

`DRC_JOBS ?= 1`. With more, `run_drc.py` starts one `klayout -b` per rule table, and each loads the whole layout (24 GB or more for this die). With FEOL off, one job ran the full die on the lane VM in 69 min at a 29.5 GB peak (scratch run `46195719904`). Of that, 5 min was the load, 18.5 min the shared derivations the deck runs even without FEOL, 34 min the Metal1 and Metaln tables, and 11 min the rest.

Alternatives:

- **The full rule set.** It's Stage D, after fill.
- **Keep the scratch tiled probe.** That's the deck the PDK no longer ships, plus 300 lines of scratch driver, at 7 h per die.

### D4. Waivers: rule × macro cell, classified by cell context

`klayout/drc-waivers.yaml` lists, per macro top cell, the rules waived for it and a reason, each line with the evidence run:

- `delay_line_D4_O1_6P000`: `Pas.a`, `Pas.b`, `M2.a`, `forbidden.pemwind`

The probe's fifth rule, SRAM `Cnt.a`, is FEOL and isn't checked (D3).

`scripts/drc_summary.py` (`python3` with `klayout.db` and `klayout.rdb`) loads the `.lyrdb`. It maps each item's cell to the macro it belongs to, using the sealed GDS's hierarchy (the cell itself, or the nearest macro top cell above it). An item is waived only if its rule is listed for that macro. Deep mode reports items in the cell where they occur. For flattened items or top-cell items it uses the location against the macro instances' boxes.

The script writes `drc-summary.txt`:

- per rule, the total, waived and not-waived counts;
- for each not-waived rule, the first 20 locations;
- the waiver list entries that found no items.

It exits 1 if any item is not waived, or if the waiver list names a rule the report's categories don't contain.

Alternatives:

- **Count-based gates ("equals 1,185,934").** Deep mode reports per cell, not per placement, so the counts differ from the flat probe, and a fixed count would break on any macro change.
- **Bounding-box tagging as in the scratch merge.** It's needed only as the fallback for flattened items. Cell context is exact.

### D5. Lane: steps in the `pnr` job, unless the measurement says otherwise

The default is two best-effort steps after "Stream GDS" in `pnr.yml`:

- "Seal + DRC (make seal drc)", with `continue-on-error`.
- "Upload DRC" (`basilisk-pnr-drc`: sealed GDS, `.lyrdb`, summary, logs; 30 days; `compression-level: 0` for the GDS).

`gds_summary.sh` grows a DRC line. If the VM measurement (task 3.x) exceeds about 3 h or about 100 GiB, DRC moves to its own job in `pnr.yml`. That job is needs-gated on `pnr` and consumes the `basilisk-pnr-gds` artifact on the same VM. The spec doesn't change either way, since it only requires the artifact and summary line.

Alternative: a separate `workflow_dispatch` workflow. It's rejected because DRC would then not run on every routed design, which is the point.

### D6. Python package for `klayout`, pinned to the binary

Add `klayout==0.30.5` to `docker/all/requirements.txt`, which is installed with `--break-system-packages` into Ubuntu's Python 3.12. The PyPI wheel is self-contained (no Qt). `smoke-test.sh` checks that `klayout.__version__` equals `klayout -v` and reads a probe GDS from `python3`.

## Risks / Trade-offs

- [Deep-mode memory/time on a 1.95 GB, 7.6 × 6.7 mm GDS is unknown] → Measure locally first (task), then on the VM. If deep mode can't finish, use `--run_mode flat` with the deck's `tiling` mode passed through a thin wrapper that calls `klayout -b -r ihp-sg13g2.drc -rd run_mode=tiling`, the same switches `run_drc.py` builds. That wrapper would be a recorded deviation, not a silent one.
- [The newer deck finds rules the 2024 deck didn't have, in standard cells or routing] → `drc_summary.py` reports them as not waived. Each one is classified like Phase 11's table: IP as shipped (waive with evidence), or flow (a new issue). The waiver list never grows without an evidence line.
- [The seal ring's inner edge versus pad-ring geometry] → The pads are empty until Stage C, so a ring-to-pad conflict can't show now. Stage C must rerun this check, and its issue (#118) says so.
- [IHP changes `run_drc.py`'s CLI or file layout] → The pin is a commit, and moving it is a reviewed change, with the stamp check catching a stale workspace.
- [The sparse fetch needs GitHub at run time on the VM] → It's the same dependency the lane already has for Bender, cached per workspace by the stamp. The workspace survives between runs on the self-hosted VM unless cleaned.
- [FEOL is off, so the design's own FEOL geometry is unchecked (D3)] → A full FEOL check is a tiled run or Stage D, recorded in `docs/infra-plan.md` as open.
- [`--mp` workers multiply memory] → `DRC_JOBS` is a variable, and the lane value comes from the measurement.

## Migration Plan

1. Land behind the existing Stage A flow. Nothing changes for runs that don't reach `basilisk.gds.gz`.
2. Archive `stream-final-gds` before this change, so `chip-finishing` exists as a main spec when this delta is applied.
3. Rollback: delete the two lane steps. `make seal drc` stays usable locally.

## Open Questions

- Whether a 42 µm margin is what IHP's tapeout guide asks for between the core boundary and the seal ring. Croc uses it, and it's a variable, so the answer changes a default, not the design.
