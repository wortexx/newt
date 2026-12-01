## ADDED Requirements

### Requirement: Image carries the chip-artwork tools

The image SHALL provide the tools the chip-artwork flow calls besides KLayout: `inkscape` and `potrace` on `PATH`, and the `PIL` (Pillow), `img2pdf`, `numpy`, `scipy` and `shapely` Python packages for the system `python3`. They SHALL work headless, with no display.

#### Scenario: Artwork tools present

- **WHEN** the image's smoke test runs
- **THEN** `inkscape --version` and `potrace --version` succeed, and `python3 -c "import PIL, img2pdf, numpy, scipy, shapely"` succeeds

#### Scenario: Headless SVG export

- **WHEN** the smoke test converts a small SVG to PNG with `inkscape` and no display set
- **THEN** the PNG is written and is not empty
