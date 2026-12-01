# Design: chip-artwork

## Context

See proposal.md for the motivation. The current state that shapes the approach:

- **Finishing chain today** (`target/ihp13/klayout/klayout.mk`): `make gds` writes
  `out/basilisk.gds.gz` (top `iguana_chip`). `make seal` writes `out/basilisk.sealed.gds.gz`
  (top `iguana_chip_sealed`, the chip moved by (42, 42) µm inside a 7,682 × 6,742 µm seal
  ring). `make drc` checks the sealed GDS. In the lane they're best-effort steps after P&R:
  stream 2.6 min, seal plus DRC 77 min (run `46252503144`).
- **IHP KLayout tech** is already fetched by `make drc-tech` into
  `target/ihp13/klayout/klayout-tech/`. Its `tech/sg13g2.lyt` has a connectivity graph from
  Metal1 through TopVia2/TopMetal2, which is what ArtistIC reads for the routing stack and
  the top metal.
- **ArtistIC** (`pulp-platform/artistic`, Apache-2.0) is a Python package plus a
  `bin/artistic` CLI. Its stages are `logo prepare` (artwork to a feature-grid mask; SVG goes
  through Inkscape), `logo merge` (KLayout: keep-out from existing top metal, then write
  `<name>_logo.gds` and `<name>_chip.gds.gz`, a new top cell `<name>_chip` that instances
  the original top and the logo cell), `render generate` (KLayout: one raw mask per layer
  and segment), `render compose` (Pillow: colours, shadow, PNG/JPEG/PDF through img2pdf) and
  `render annotate` (module outlines traced from a placed DEF with potrace, labels written
  as SVG and exported by Inkscape). Croc pins commit `c744c4f` (v0.1.0 + 18) as a submodule,
  with `artistic/croc.toml`.
- **Top metal on this die.** TopMetal2 carries the core power grid (6 µm stripes, two per
  138 µm, `power_grid_stripes.tcl`), the core power ring, the macro grids and top-level
  pins. A logo there is cut into bands by the grid.
- **Synth cache key.** The lane's key hashes `iguana.mk`, `tools.mk`, `Makefile`,
  `target/ihp13/{pdk,src,yosys,pickle}`, `hw`, `Bender.*`. Nothing in this change may touch
  those, or the next lane run resynthesizes for nothing.

## Goals / Non-Goals

**Goals:**

- One command each for the logo and the render, run locally or in the lane on any sealed
  GDS and DEF.
- The DRC of Stage B checks what is actually the final layout, logo included.
- A thesis figure that can be regenerated from a run, not hand-edited.

**Non-Goals:**

- ArtistIC's zoomable tile map (`map generate/build`). It's 16k × 16k px in croc, and the
  thesis needs a figure, not a web viewer. It can be added later with a `[map]` table.
- Density checks of the logo. The minimal DRC has `--no_density`; TopMetal2 density is a
  Stage D (fill and full DRC) concern.
- Designing the logo artwork. The user supplies it.
- Changing ArtistIC. Problems found go upstream or into `newt.toml`, not into a fork.

## Decisions

### D1. ArtistIC fetched at a pinned commit, not a submodule

`make artwork-tool` (`scripts/fetch_artistic.sh`) clones `pulp-platform/artistic` at
`ARTISTIC_REV := c744c4f0d0cd54966d218ca5a1bc3e6792a23fc1` into
`target/ihp13/artistic/artistic/` (git-ignored), checks HEAD, and writes a stamp, the same
way `fetch_klayout_tech.sh` does. It's croc's pin, so newt starts from the version croc's
flow exercises.

Alternatives:

- **A git submodule, as croc has.** `iguana.mk`'s dependency step runs `git submodule update
  --init --recursive`, so every hardware build would clone it, and the repo has one
  submodule today (the PDK). The fetch keeps it to the targets that need it.
- **The v0.1.0 tag.** It's 18 commits behind croc's pin, which added the density outline
  method and the shadow that croc's render uses.
- **pip.** ArtistIC isn't on PyPI.

### D2. Project file in `target/ihp13/artistic/`, make targets from `klayout.mk`

`target/ihp13/artistic/newt.toml` holds `[design]`, `[technology]`, `[logo]`, `[render]`,
`[render.shadow]`, `[render.outlines]` and `[palettes.newt]`. Paths in it are relative to
the file. `target/ihp13/artistic/artistic.mk` defines `artwork-tool`, `logo`, `render`,
`artwork` (both) and `artwork-clean`, and calls `bin/artistic` stages one by one. It's
included from `klayout.mk`, not `iguana.mk` (Context: synth cache key).

The input and output files are set from the Makefile, not hard-coded in the TOML.
ArtistIC reads the GDS path from `[design].gds`, so `artistic.mk` writes a generated
project file `work/newt.gen.toml`: the checked-in TOML plus the actual sealed GDS path, the
DEF path for outlines and the technology file. That way `GDS_DEF=…` and a downloaded
artifact work the same as the flow's own outputs, as for `make gds`/`seal`.

`[technology].file` points at the pinned `sg13g2.lyt` from `make drc-tech`, so the layer
numbers come from the same tech as the DRC. `logo` and `render` depend on `drc-tech` and
`artwork-tool`.

### D3. Logo: TopMetal2, croc's feature grid, user artwork with a placeholder

- **Layer** `top-metal`, which resolves to TopMetal2.
- **Grid** as croc: `feature_um = 4`, `pitch_um = 6`, `spacing_um = 2`,
  `max_feature_um = 30`, `dither = "threshold"`. 4 µm squares 2 µm apart clear TopMetal2's
  minimum width and spacing (1.64 µm each), and the 2 µm keep-out exceeds the minimum
  spacing to existing TopMetal2. The DRC (D4) confirms it rather than this design asserting
  it.
- **Size and place** start at 1,500 × 1,500 µm, centred on the die, then get tuned once
  `logo merge` reports how many features the grid and the macros reject.
  `<name>_logo_geometry.svg` shows the actual metal. The values settled on are recorded in
  `newt.toml` with the counts.
- **Artwork.** The user's file is `target/ihp13/artistic/src/logo.svg` (or `logo.png`). It's
  checked in when supplied. Until then `src/logo_placeholder.svg` stands in: the name
  "newt", the thesis line, and ArtistIC's `{{date}}` and `{{git_revision}}` placeholders, so
  every die says what it was built from. `artistic.mk` picks `logo.svg`, then `logo.png`,
  then the placeholder, and prints which one it used.
- **Output.** `logo merge` writes `work/basilisk_chip.gds.gz`. `artistic.mk` copies it to
  `target/ihp13/klayout/out/basilisk.logo.gds.gz` next to the other finishing outputs. Its
  top cell is `basilisk_chip`, holding `iguana_chip_sealed` and `basilisk_logo`.

Alternatives:

- **TopMetal1.** It's under TopMetal2 and less visible in a die photo, and the macros'
  TopMetal1 grids cover more of the die.
- **A logo region at the die edge, clear of the grid.** The core ring and pads leave no
  wide strip without TopMetal2 inside the seal ring, and the logo would be small. The grid
  bands in the centre are the visual cost, and croc accepts the same.

### D4. DRC runs on the finished GDS

`klayout.mk` gets `DRC_GDS ?= $(SEAL_OUT)` and `DRC_TOP ?= $(TOP_DESIGN)_sealed`, which is
the default Stage B behaviour. `make drc DRC_GDS=out/basilisk.logo.gds.gz
DRC_TOP=basilisk_chip` checks the logo GDS. The lane passes the logo GDS when `make logo`
succeeded. The DRC is one run either way (75 min), because the logo GDS contains the
sealed design unchanged.

`drc_summary.py` needs no change. Logo items lie in `basilisk_logo` or the top cell, which
belong to no macro, so they're never waived. `drc_summary_line.sh` adds which GDS was
checked.

Alternatives:

- **DRC only the logo cell.** That misses the logo-to-grid spacing, which is the one risk
  the logo brings.
- **Two DRC runs, sealed and logo.** That doubles 75 min for no information: a clean logo
  GDS implies a clean sealed GDS, and a failed logo falls back to the sealed GDS.

### D5. Render: whole die, routing layers, outlines from the DEF

- `[render] input = "logo"`, `layers = "routing"` (Cont through TopMetal2),
  `resolution = [4096, 3595]` (the seal ring's aspect), `overrender = 2`, `max_px_tile`
  bounding KLayout's memory, `formats = ["png", "jpg", "pdf"]`, and a shadow as croc's.
  The palette starts from croc's per-layer colours. TopMetal2 is drawn translucent, or the
  power grid hides everything under it.
- `[render.outlines]` uses `method = "density"`, the final DEF and the macro LEFs, with
  `offset_um = [42, 42]` (the seal shift). Modules are keyed by the DEF's hierarchy names.
  The draft list is CVA6 (`i_core_cva6`), the Keccak CV-X-IF coprocessor
  (`i_keccak_cvxif`), the Keccak MMIO accelerator (`i_keccak_mmio`), the LLC (`i_llc`), iDMA
  (`i_idma`), the serial link, HyperBus, VGA, USB, and the debug module.
  It's checked against the DEF's component names before it's fixed. A module that matches
  no component is an error in `newt.toml`, not a silent gap.
- The SRAM macros are not outlined on their own. All 32 sit inside CVA6's caches or the
  LLC, and the density method refuses macros that fall in two module groups ("density
  outlines require non-overlapping macro groups"). Found during apply (task 5.3). The
  alternative, `method = "placement"` with SRAM keys, was rendered too. It gives every SRAM
  its own box, but with thin unfilled outlines, a stray sliver and crowded labels, and it
  takes 42 min against 26. The user chose density without the SRAM keys. The SRAMs stay
  plain to see as macro blocks in the layout under the outlines.
- The resolution, and with it the time and memory, is measured on the full die locally and
  on the VM before the lane timeout is set.

### D6. Lane order and artifacts

Inside the `pnr` job, after "Stream GDS":

1. "Seal (make seal)", split out of today's "Seal + minimal DRC" step.
2. "Logo (make logo)": best-effort, when the sealed GDS exists.
3. "Minimal DRC (make drc)": on the logo GDS if step 2 wrote it, else on the sealed GDS.
4. "Render (make render)": best-effort, when the logo GDS exists. It runs after the DRC,
   so a slow render can't delay the DRC result.

Uploads:

- `basilisk-pnr-drc`, unchanged: the sealed GDS, the seal log and `drc-minimal/`.
- New `basilisk-pnr-artwork`: the logo GDS, `logo_merge.json`, the logo geometry SVG, the
  plain and annotated renders (PNG, JPEG, PDF), and the artwork logs. 30 days,
  `compression-level: 0`, `if-no-files-found: ignore`.

The run summary gets one artwork line: the logo feature count and which artwork, or the
failure; plus whether the render was written.

Alternative: **a separate job from the artifacts.** It would download about 420 MB and
need its own VM slot. The steps are measured first; D5 of `seal-and-drc-gds` already set
the bar: in the `pnr` job unless a step takes more than about 3 h or 100 GiB.

### D7. Image: Inkscape and potrace from Ubuntu, Pillow, img2pdf, NumPy, SciPy and Shapely from PyPI

`docker/all/packages.txt` adds `inkscape` and `potrace`. `requirements.txt` adds `Pillow`
and `img2pdf`, pinned. Inkscape 1.2 (Ubuntu 24.04) exports headless with
`--export-filename`, which is how ArtistIC calls it. `pikepdf` isn't listed, since only
ArtistIC's poster sheets use it, but img2pdf pulls it in anyway.

`requirements.txt` also adds `numpy`, `scipy` and `shapely`, pinned. ArtistIC's density
outlines (D5) need them. This was found during apply, when `render annotate` failed in the
first full render (task 5.3).

The smoke test adds version checks and one headless SVG-to-PNG export (spec
`eda-tooling-image`).

Alternatives:

- **The Inkscape AppImage.** It needs FUSE or extraction in the container, for no gain over
  the distro package.
- **Logo as PNG only, to avoid Inkscape.** That only helps one of three users: the outline
  labels still need it, and SVG artwork with `{{git_revision}}` is the point of the
  placeholder.

### D8. Thesis figure committed from a run

`docs/figures/die/` gets the plain and the annotated render (JPEG, plus a PDF if it's
under about 5 MB) of P&R run `46252503144`. Its layout is identical, cell for cell, to
`45365266924`, the reference run, and it has a published DEF and sealed GDS. A `README.md`
there names the run, the commit, the ArtistIC pin and the artwork, and says the figure
comes from `make artwork` and how to regenerate it.

## Risks / Trade-offs

- [Inkscape adds a few hundred MB to the image] → Measured in the tasks and recorded. The
  image is already over 10 GB, and a separate artwork image would mean a second image to
  pin and pull.
- [The power grid leaves the logo in narrow bands] → `logo_merge.json` reports the
  rejected features. The size, place and grid get tuned in `newt.toml` until the logo
  reads, and the geometry SVG is reviewed before the figure is committed.
- [The render of a 2 GB GDS takes too long or too much memory in the lane] → Measured
  first. `max_px_tile` and `segments` bound KLayout's memory. If it's still too long, the
  lane renders at a lower resolution and the thesis figure is made locally at full size.
- [The logo breaks a TopMetal2 rule the keep-out doesn't model, e.g. width-dependent
  spacing to the 26 µm ring] → D4's DRC on the logo GDS catches it as non-waived items.
  The fix is a larger `spacing_um`, not a waiver.
- [ArtistIC's CLI or record format changes upstream] → The commit pin. A move is a
  reviewed change, with the stamp catching a stale workspace.
- [Logo raises local TopMetal2 density beyond the density rules] → Not checked by the
  minimal DRC (`--no_density`). Recorded as open for Stage D, which runs density with fill.

## Migration Plan

Additive. Merge first, then the `:dev` rebuild, then the next routed lane run publishes
`basilisk-pnr-artwork`. Until the image has the tools, the logo and render steps fail
best-effort, and the DRC falls back to the sealed GDS (D6), which is today's behaviour. To
roll back, revert the lane steps. The Stage B targets don't depend on any of this.

## Open Questions

- The final logo size and offset: they're set by the reject counts once the user's artwork
  is in (D3), without changing the approach.
- The render resolution the lane can afford: it's set by the measurement (D5).
