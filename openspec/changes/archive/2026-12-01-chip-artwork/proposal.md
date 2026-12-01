# Proposal: logo on top metal and die render with ArtistIC (Phase 19 Stage E)

## Why

The thesis needs a picture of the chip, and the flow can't make one. Stages A and B give a
sealed GDS with a minimal DRC (`stream-final-gds`, `seal-and-drc-gds`), but nothing turns
that layout into an image, and the die carries no mark of its own. Croc does both with
ArtistIC (`pulp-platform/artistic`): it places a logo on top metal clear of the existing
metal, and renders the die with module outlines from the placed DEF. Stage E brings that to
newt (issue #117, `docs/infra-plan.md` Phase 19). It doesn't move a synthesis or P&R input,
so no PPA number changes.

## What Changes

- **ArtistIC, pinned.** `make artwork-tool` fetches ArtistIC at croc's pin (`c744c4f`,
  v0.1.0 + 18) into a git-ignored directory. A project file
  `target/ihp13/artistic/newt.toml` sets the logo, the render and the palette. The layer
  stack comes from the pinned IHP KLayout tech that Stage B fetches.
- **Logo on top metal.** `make logo` turns the logo artwork into a grid of square TopMetal2
  features. It drops every feature that would come within the spacing of existing
  TopMetal2 (the 138 µm power grid, macro grids, pins) and merges the rest into the sealed
  GDS. The result is `basilisk.logo.gds.gz`. The artwork is the user's own SVG or PNG at a
  fixed path. Until it's supplied, a placeholder SVG with the project name, date and git
  revision stands in, and so does the same placeholder for any checkout without the art.
- **DRC on the final GDS.** The minimal DRC from Stage B gains a choice of input. The lane
  checks the logo GDS when the logo step succeeded, and the sealed GDS otherwise. Logo
  items in the design's own geometry aren't waived, so a bad logo shows up as non-waived
  DRC items.
- **Die render.** `make render` renders the logo GDS: one colour per routing layer, a
  shadow, and a version with module outlines (CVA6, the Keccak CV-X-IF coprocessor and the
  MMIO accelerator, LLC, the IO blocks) traced from the final DEF. Outputs are PNG,
  JPEG and PDF. The render of P&R run `45365266924`'s layout goes into `docs/figures/die/`
  for the thesis.
- **Tooling image.** `newt-eda` gains Inkscape, potrace, Pillow, img2pdf, NumPy, SciPy and
  Shapely, which ArtistIC uses for SVG artwork, outline tracing, density outlines and PDF
  output.
- **P&R lane.** After seal, the lane merges the logo, runs the DRC on the logo GDS and
  renders it. It publishes a `basilisk-pnr-artwork` artifact (logo GDS, logo geometry,
  render images) and adds a summary line. Like the stream, seal and DRC, it's best-effort
  and never fails the run.
- **Docs.** `docs/pnr-pipeline.md` (logo and render), the Stage E part of
  `docs/infra-plan.md`, and `AGENTS.md`'s command reference.

Flow stages touched: backend finishing (after seal), CI and the tooling image. No RTL, sim,
synth or P&R stage changes.

## Capabilities

### New Capabilities

None. The behaviour belongs in the existing `chip-finishing` capability.

### Modified Capabilities

- `chip-finishing`: adds the logo merge and the die render. "Minimal DRC with an IP waiver
  list" changes so that the DRC can check the logo GDS, not only the sealed GDS.
- `ci-pipeline`: "P&R lane publishes the sealed GDS and the minimal DRC result" runs the
  DRC on the logo GDS when there is one. A new requirement covers the artwork artifact.
- `eda-tooling-image`: a new requirement for the artwork tools.

## Impact

- **New:** `target/ihp13/artistic/` (`newt.toml`, `artistic.mk`, the logo artwork slot and
  placeholder, a fetch script); `docs/figures/die/` (the thesis render).
- **Changed:** `target/ihp13/klayout/klayout.mk` (DRC input variables, and it includes
  `artistic.mk`, so `iguana.mk`, a synth cache key input, stays untouched),
  `.github/workflows/pnr.yml`,
  `docker/all/packages.txt` and `requirements.txt`, `docker/smoke-test.sh`, docs.
- **Dependencies:** ArtistIC (Apache-2.0) fetched at a pinned commit, not vendored.
  Inkscape and potrace from Ubuntu 24.04. Pillow, img2pdf, NumPy, SciPy and Shapely from PyPI.
- **Image size:** Inkscape adds a few hundred MB to `newt-eda`; it's measured in the tasks.
- **Lane time:** the logo merge reads the 2 GB sealed GDS, and the render runs KLayout over
  it. Both are measured on the VM before their lane timeouts are set. The DRC stays one
  run, now on the logo GDS.
- **Not affected:** synthesis and P&R inputs (the lane's synth cache key), the PDK
  submodule, PPA numbers.
