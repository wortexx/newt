#!/usr/bin/env python3
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Layer statistics for fill (change fill-and-signoff-drc, design D1).
#
#   gds_stats.py stats <in.gds[.gz]> <out.json>   # read once, write the numbers
#   gds_stats.py compare <before.json> <after.json>
#
# `stats` records the top cell, the shapes per layer/datatype summed over the
# hierarchy (each cell counted once, so it is cheap on the full die), the
# EdgeSeal (39/0) shape count, and the flat number of fill shapes (datatype 22)
# per layer. `compare` exits 1 when the top cell or any non-fill layer differs:
# fill may only add datatype-22 shapes, in new cells.

import json
import sys

FILL_DATATYPE = 22
EDGE_SEAL = (39, 0)


def stats(gds, out):
    import klayout.db as db

    layout = db.Layout()
    layout.read(gds)
    tops = [c.name for c in layout.top_cells()]
    per_layer = {}
    fill_layers = []
    for li in layout.layer_indexes():
        info = layout.get_info(li)
        n = sum(c.shapes(li).size() for c in layout.each_cell())
        if n:
            per_layer[f"{info.layer}/{info.datatype}"] = n
        if info.datatype == FILL_DATATYPE:
            fill_layers.append((li, info.layer))

    # Flat instance multiplicity of every cell, top-down.
    mult = {c.cell_index(): 0 for c in layout.each_cell()}
    for t in layout.top_cells():
        mult[t.cell_index()] = 1
    for ci in layout.each_cell_top_down():
        m = mult[ci]
        if not m:
            continue
        for inst in layout.cell(ci).each_inst():
            mult[inst.cell_index] += m * inst.size()
    fill = {}
    for li, layer in fill_layers:
        n = sum(c.shapes(li).size() * mult[c.cell_index()] for c in layout.each_cell())
        if n:
            fill[str(layer)] = n

    data = {"gds": gds, "tops": tops, "layers": per_layer,
            "edge_seal": per_layer.get("%d/%d" % EDGE_SEAL, 0), "fill_shapes": fill}
    with open(out, "w") as f:
        json.dump(data, f, indent=1, sort_keys=True)
    print(f"{gds}: top {', '.join(tops)}, EdgeSeal shapes {data['edge_seal']}, "
          f"fill shapes {fill or 'none'}")
    return 0


def compare(before, after):
    with open(before) as f:
        a = json.load(f)
    with open(after) as f:
        b = json.load(f)
    bad = []
    if a["tops"] != b["tops"]:
        bad.append(f"top cells {a['tops']} -> {b['tops']}")
    keys = {k for k in a["layers"].keys() | b["layers"].keys()
            if int(k.split("/")[1]) != FILL_DATATYPE}
    for k in sorted(keys, key=lambda s: tuple(map(int, s.split("/")))):
        if a["layers"].get(k, 0) != b["layers"].get(k, 0):
            bad.append(f"layer {k}: {a['layers'].get(k, 0)} -> {b['layers'].get(k, 0)} shapes")
    for line in bad:
        print(f"ERROR: drawing layer changed by fill: {line}", file=sys.stderr)
    if not bad:
        print(f"drawing layers unchanged: {len(keys)} non-fill layers, top {', '.join(b['tops'])}")
    return 1 if bad else 0


def main(argv):
    if len(argv) == 4 and argv[1] == "stats":
        return stats(argv[2], argv[3])
    if len(argv) == 4 and argv[1] == "compare":
        return compare(argv[2], argv[3])
    print("usage: gds_stats.py stats <gds> <json> | compare <before.json> <after.json>",
          file=sys.stderr)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except SystemExit:
        raise
    except Exception as exc:
        print(f"ERROR: {type(exc).__name__}: {exc}", file=sys.stderr)
        sys.exit(2)
