# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Small test layout for fill and full DRC (change fill-and-signoff-drc, task
# 1.1): a few rows of IHP standard cells, Metal1-Metal5 routing stubs and a
# TopMetal2 rectangle standing in for the logo (cell basilisk_logo), in a
# 200 x 200 um chip.
#
#   klayout -b -rd stdcell_gds=<sg13g2_stdcell.gds> -rd out_file=<chip.gds.gz> \
#              -r make_testchip.py
#
# Top cell: signoff_test. make_testchip.sh seals it with the repo's own seal
# ring scripts. Not meant to be DRC-clean: it only has to exercise every part.

import sys

import pya


def fail(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def rd(name):
    value = globals().get(name)
    if value in (None, ""):
        fail(f"ERROR: missing -rd {name}=...")
    return value


stdcell_gds, out_file = rd("stdcell_gds"), rd("out_file")
CELLS = ["sg13g2_inv_1", "sg13g2_nand2_1", "sg13g2_dfrbp_1", "sg13g2_buf_4", "sg13g2_fill_2"]
ROW_H = 3.78        # sg13g2 row height, um
ROWS, ROW_W = 6, 120.0
X0, Y0 = 20.0, 20.0

layout = pya.Layout()
layout.dbu = 0.001
layout.read(stdcell_gds)
top = layout.create_cell("signoff_test")
um = lambda v: int(round(v / layout.dbu))

lib = {}
for name in CELLS:
    cell = layout.cell(name)
    if cell is None:
        fail(f"ERROR: {stdcell_gds} has no cell {name}")
    lib[name] = cell

# Rows of abutted cells, every other row flipped, like a placed core.
for r in range(ROWS):
    x, i = X0, r
    while True:
        cell = lib[CELLS[i % len(CELLS)]]
        w = cell.dbbox().width()
        if x + w > X0 + ROW_W:
            break
        y = Y0 + r * ROW_H
        trans = pya.Trans(pya.Trans.M0, um(x), um(y + ROW_H)) if r % 2 else pya.Trans(um(x), um(y))
        top.insert(pya.CellInstArray(cell.cell_index(), trans))
        x += w
        i += 1

# Routing stubs above the rows on Metal1-Metal5 (8, 10, 30, 50, 67 / 0).
for n, layer in enumerate((8, 10, 30, 50, 67)):
    li = layout.layer(layer, 0)
    for k in range(4):
        y = 60.0 + n * 12.0 + k * 2.0
        top.shapes(li).insert(pya.Box(um(20.0), um(y), um(140.0), um(y + 0.5)))

# TopMetal2 (134/0) rectangle: the logo stand-in, in its own cell named like
# the real logo cell, so the summary's "logo is never waived" rule applies.
logo = layout.create_cell("basilisk_logo")
logo.shapes(layout.layer(134, 0)).insert(pya.Box(um(120.0), um(130.0), um(170.0), um(180.0)))
top.insert(pya.CellInstArray(logo.cell_index(), pya.Trans()))

# Drop the library cells nobody uses.
used = set(top.called_cells()) | {top.cell_index()}
layout.delete_cells([c.cell_index() for c in layout.each_cell() if c.cell_index() not in used])

options = pya.SaveLayoutOptions()
options.write_context_info = False
layout.write(out_file, options)
print(f"test chip: {top.name}, bbox {top.dbbox()} -> {out_file}")
