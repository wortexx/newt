# Proposal: seal ring and minimal DRC with IHP's KLayout tech (Phase 19 Stage B)

## Why

Stage A (`stream-final-gds`) gives the flow a GDS, but no seal ring and no DRC the flow
owns. The only signoff DRC so far is a scratch probe: the 2024-02 PDK pin's minimum deck,
rewritten by hand, swept in 56 one-millimetre tiles over about 7 h. The pinned PDK
(`4fdc719`) has none of IHP's current KLayout tooling. That tooling is the maintained
`run_drc.py` runner and decks, plus the seal-ring PCell. So the flow can't produce a sealed
die or a repeatable DRC result. Croc gets both from a newer IHP-Open-PDK, and newt can do
the same without moving any synthesis or P&R input (issue #116, `docs/infra-plan.md`
Phase 19).

## What Changes

- **Side-loaded KLayout tech.** A pinned, sparse fetch of IHP-Open-PDK `e73adb4`
  (2026-11-10). It takes only `versions.txt` and `ihp-sg13g2/libs.tech/klayout` (minus
  test data), plus the `pycell4klayout-api` submodule at that commit's gitlink. It lands
  in a git-ignored directory through a Make target. The existing PDK submodule
  (`4fdc719`) and every LEF, Liberty and GDS view stay as they are.
- **Seal ring.** `make seal` reads the die from the DEF and generates IHP's seal ring
  around the die plus a margin. It calls the PDK's `sealring_code.py` directly, like
  croc. It writes `basilisk.sealed.gds.gz` with top cell `iguana_chip_sealed`.
- **Minimal DRC.** `make drc` runs IHP's `run_drc.py --minimum_drc --no_density --no_feol`
  on the sealed GDS, as croc does (FEOL's full-chip connectivity step doesn't finish on
  this die in 24 h; design D3). A summary step classifies every item against a checked-in IP waiver list
  (rule × macro). It fails on any item outside the list.
- **Tooling image.** `newt-eda` gains the `klayout==0.30.5` Python package.
  `run_drc.py` imports `klayout.db`, and the package matches the KLayout binary from
  Stage A.
- **P&R lane.** After the GDS stream, the lane seals the GDS and runs the minimal DRC.
  It publishes the sealed GDS and the DRC report, and adds a summary line. Where this
  runs (in the `pnr` job or a job of its own) follows the measured runtime.
- **Docs.** `docs/pnr-pipeline.md` and the Stage B part of `docs/infra-plan.md`. The
  scratch tiled probe is retired as the DRC method, and its 2026-11-24/25 result stays
  as the historical baseline.

Flow stages touched: backend finishing (after `final`), CI, and the tooling image. No RTL,
sim, synth or P&R stage changes, so no PPA number moves.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `chip-finishing`: adds sealing the streamed GDS and a minimal signoff DRC with an IP
  waiver list. Stage A (`stream-final-gds`) introduces this capability and isn't archived
  yet. Archive it first, so this change's requirements are added to it.
- `eda-tooling-image`: the image also carries KLayout's Python package at the binary's
  version.
- `ci-pipeline`: the P&R lane also publishes the sealed GDS and the minimal DRC result.

## Impact

- **New:**
  - `target/ihp13/klayout/scripts/{seal_ring.py,merge_seal.py,drc_summary.py}`
  - `target/ihp13/klayout/drc-waivers.yaml`
  - Make targets `drc-tech`, `seal`, `drc` in `klayout.mk`
- **Changed:** `target/ihp13/klayout/klayout.mk`, `.gitignore`,
  `docker/all/requirements.txt`, `docker/smoke-test.sh`, `.github/workflows/pnr.yml`,
  `docs/pnr-pipeline.md`, `docs/infra-plan.md`, `AGENTS.md`
- **Network:** `make drc-tech` fetches a few MB from GitHub once per workspace. The
  IHP-Open-PDK sparse paths are about 4 MB of blobs without test data, plus
  `pycell4klayout-api`.
- **Runtime:** unknown until measured. The probe needed 14.8 GB peak per 1 mm tile in
  flat mode. `run_drc.py` runs deep (hierarchical) mode on the whole die. The VM has
  128 GiB.
- **Thesis:** a sealed die and a reproducible DRC statement ("only shipped IP items
  remain") for the chapter on physical results. Stage E's die render uses the sealed
  GDS.
