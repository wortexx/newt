# Die render

The finished newt die: the routed Basilisk SoC with the SHA-3 (Keccak) CV-X-IF
coprocessor and the Keccak MMIO accelerator, in IHP SG13G2, sealed, with the
logo on TopMetal2.

| File | What |
| --- | --- |
| `basilisk_render.jpg` | Plain render of the whole sealed die (7,682 × 6,742 µm) with the logo |
| `basilisk_modules.jpg` | The same with module outlines and labels from the DEF |

Both are 4,256 × 3,755 px. The PDFs (27 and 33 MB) are left out; `make render`
writes them next to the JPEGs.

## Where they come from

- **Layout:** P&R run `45365266924`: its DEF and the sealed GDS from its Stage B
  seal. Run `46252503144` (`main` at `488186b`) has the same layout cell for cell
  and publishes both, as `basilisk-pnr-def` and `basilisk-pnr-drc`.
- **Commit:** rendered on branch `chip-artwork` on top of `d204b50`, before that
  change was merged. The logo stamp reads `d204b50` and 2026-11-30.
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

In the `newt-eda` image (`./use-docker.sh`), with the two artifacts of run
`46252503144` downloaded:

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
empty. Take the JPEGs from `target/ihp13/artistic/work/` instead (this is how
the committed ones were made).
