# Die render

The finished newt die: the routed Basilisk SoC with the SHA-3 (Keccak) CV-X-IF
coprocessor and the Keccak MMIO accelerator, in IHP SG13G2, sealed, with the
logo on TopMetal2, inside IHP's public `sg13g2_io` pad ring with `bondpad_70x70`
bondpads (Phase 19 Stage C, change `public-io-ring`).

| File | What |
| --- | --- |
| `basilisk_render.jpg` | Plain render of the whole sealed die (7,562 × 6,622 µm) with the logo |
| `basilisk_modules.jpg` | The same with module outlines and labels from the DEF |

Both are 4,256 × 3,747 px, copied unchanged from the `basilisk-pnr-artwork`
artifact of the run below. The PDFs and PNGs in that artifact (27-33 MB each)
are left out.

## Where they come from

- **Run:** P&R lane run `48740858196` on `main` at `ee43c26` (the merge of
  `public-io-ring`), the Stage C reference. It resumed from run `48446420637`
  (task 7.1 of `public-io-ring`) and redid only the `final` stage, with the
  finishing steps (stream, seal, logo, minimal DRC, render). The logo stamp
  reads 2026-12-11 and `ee43c26`.
- **Layout:** the DEF and sealed GDS of that run's `final` stage, built from
  the routing checkpoint of run `48214832336` (CTS through `drt`), whose
  placement comes from run `47901066235`. The die is 7,478 × 6,538 µm, the
  core the same as before the pad-ring change; the 42 µm seal margin gives
  the 7,562 × 6,622 µm render.
- **Tool:** [ArtistIC](https://github.com/pulp-platform/artistic) at `c744c4f0`
  (`ARTISTIC_REV` in `target/ihp13/artistic/artistic.mk`), configured by
  `target/ihp13/artistic/newt.toml`.
- **Artwork:** `target/ihp13/artistic/src/logo.svg`, traced from
  `src/logo_source.png` by `scripts/logo_to_svg.sh --spots --stamp`, in a
  4,200 × 4,200 µm box at the die centre.
- **Outlines:** ArtistIC's density method, with 12 modules: CVA6, Keccak CV-X-IF,
  Keccak MMIO, LLC, iDMA, serial link, HyperBus, VGA, USB, SPI, I2C and debug.
  The SRAM macros are drawn as part of CVA6 and the LLC.

## Regenerate

The simplest way is another lane run (`pnr.yml`, with `resume_from_run` and
`resume_exclude=final`), which takes about 1 h 40 min and publishes the JPEGs in
`basilisk-pnr-artwork`. Locally, in the `newt-eda` image (`./use-docker.sh`),
with the two artifacts of run `48740858196` downloaded:

```bash
mkdir -p target/ihp13/klayout/out
cp basilisk-pnr-drc/basilisk.sealed.gds.gz target/ihp13/klayout/out/
make -C target/ihp13/klayout -f klayout.mk artwork GDS_DEF=$PWD/basilisk-pnr-def/basilisk.final.def
cp target/ihp13/klayout/out/render/basilisk_render.jpg target/ihp13/klayout/out/render/basilisk_modules.jpg docs/figures/die/
```

`make artwork` runs `make logo` and `make render`: about 26 + 77 minutes and
5 GiB under amd64 emulation. The stamp will read the date and commit of the
new run. On a macOS Docker bind mount, `render annotate` exits 1 after writing
its images, because it can't remove its temp directory, so `render/` stays
empty. Take the JPEGs from `target/ihp13/artistic/work/` instead. On Linux it
exits 0.
