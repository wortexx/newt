#!/usr/bin/env python3
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Check that the logo keeps clear of the design's top metal (change
# chip-artwork, spec chip-finishing "Logo clear of existing top metal").
#
#   check_logo_clearance.py --gds basilisk.logo.gds.gz [--logo-cell basilisk_logo]
#       [--design-cell iguana_chip_sealed] [--layer 134/0] [--spacing 2.0]
#
# Fails (exit 1) when a logo shape overlaps the design's shapes on the layer or
# lies closer than --spacing um to them, or when the logo cell has shapes on
# any other layer. Exit 2 on bad input. Measured under the GDS's single top
# cell, so instance placement is taken into account.

import argparse
import sys

import klayout.db as db

MAX_LOCATIONS = 20


def region_under(layout, top, cell, layer):
    """Flat region of `layer` shapes in `cell` and every cell below it, as placed under `top`."""
    it = db.RecursiveShapeIterator(layout, top, layer)
    it.unselect_all_cells()
    # select_cells takes the named cells only, not their children: the design's
    # top metal sits in sub-cells (the stream's top, macros, the seal ring).
    it.select_cells([cell.cell_index()] + list(cell.called_cells()))
    return db.Region(it)


def main():
    ap = argparse.ArgumentParser(description="Check the logo's clearance to the design's top metal.")
    ap.add_argument("--gds", required=True)
    ap.add_argument("--logo-cell", default="basilisk_logo")
    ap.add_argument("--design-cell", default="iguana_chip_sealed")
    ap.add_argument("--layer", default="134/0", help="layer/datatype (TopMetal2: 134/0)")
    ap.add_argument("--spacing", type=float, default=2.0, help="minimum clearance in um")
    args = ap.parse_args()

    layout = db.Layout()
    layout.read(args.gds)
    tops = layout.top_cells()
    if len(tops) != 1:
        raise ValueError(f"{args.gds}: expected one top cell, found {len(tops)}")
    top = tops[0]
    logo = layout.cell(args.logo_cell)
    design = layout.cell(args.design_cell)
    for name, cell in ((args.logo_cell, logo), (args.design_cell, design)):
        if cell is None:
            raise ValueError(f"{args.gds}: no cell {name}")
    ln, dt = (int(v) for v in args.layer.split("/"))
    layer = layout.find_layer(ln, dt)
    if layer is None:
        raise ValueError(f"{args.gds}: no layer {args.layer}")

    problems = []
    for li in layout.layer_indexes():
        if li != layer and not logo.shapes(li).is_empty():
            problems.append(f"logo has shapes on {layout.get_info(li)}")

    logo_region = region_under(layout, top, logo, layer).merged()
    design_region = region_under(layout, top, design, layer).merged()
    spacing = int(round(args.spacing / layout.dbu))

    overlaps = logo_region & design_region
    close = logo_region.separation_check(design_region, spacing)
    for poly in list(overlaps.each())[:MAX_LOCATIONS]:
        problems.append(f"overlap at {poly.bbox().to_dtype(layout.dbu)}")
    for pair in list(close.each())[:MAX_LOCATIONS]:
        problems.append(f"{pair.distance() * layout.dbu:.3f} um apart at "
                        f"{pair.bbox().to_dtype(layout.dbu)}")

    print(f"logo shapes: {logo_region.count()}, design {args.layer} shapes: {design_region.count()}, "
          f"overlaps: {overlaps.count()}, closer than {args.spacing} um: {close.count()}")
    for p in problems:
        print(f"  {p}")
    print("clearance: " + ("FAIL" if problems else "OK"))
    return 1 if problems else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except Exception as exc:  # bad input is 2, never "violations" (1)
        print(f"ERROR: {type(exc).__name__}: {exc}", file=sys.stderr)
        sys.exit(2)
