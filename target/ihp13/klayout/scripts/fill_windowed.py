#!/usr/bin/env python3
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Runs IHP's Activ/GatPoly filler macro window by window (change
# fill-and-signoff-drc, design D1). Flat on the full die it peaked at 124 GiB
# and was killed on the 128 GB VM: its keep-outs are grown copies of every
# Cont, Activ and GatPoly shape, 85 M, 25 M and 18 M flat. KLayout's tiled mode
# does not help, as it keeps each intermediate layer flat for the whole die.
#
#   fill_windowed.py <klayout> <macro.lym> <in.gds> <out.gds> <work dir> \
#                    <window um> <margin um> <jobs>
#
# 1. The fill area is the hole of the flat EdgeSeal (39/0) shapes, as in the
#    macro (`EdgeSeal.holes`).
# 2. The die is cut into <window um> squares. Each window plus <margin um> on
#    every side is clipped out of the layout into its own GDS, with the fill
#    area inside it drawn on a marker layer.
# 3. <jobs> KLayout processes at a time run the macro on one window each, flat
#    and unchanged except that its fill area is read from the marker layer (a
#    clipped seal ring has no hole).
# 4. Each window keeps the fill placements whose origin lies in the window
#    itself; they are inserted into the input layout, which is written to
#    <out.gds>.
# The fill grid is fixed to the layout origin, not to a window, so each grid
# position is decided once, by the window that owns it, with every shape
# within <margin um> in view. <margin um> must cover the macro's largest
# keep-out (1.5 um, AFil.i) plus a fill cell (5 um).
#
# Run as a worker by KLayout itself (step 3):
#   klayout -zz -rd macro=<patched.lym> -rd output_file=<out> -r fill_windowed.py <window.gds>

import os
import pathlib
import subprocess
import sys
import time

FILL_AREA = "cellframe1 = EdgeSeal.holes"
MARKER = (2047, 0)  # not an IHP layer; checked empty below
MACRO_CELLS = ("Act_FILL_CELL", "GatP_FILL_CELL")


def worker():
    """Inside KLayout: run the patched macro on the loaded window and write it."""
    import pya  # pylint: disable=import-error,import-outside-toplevel
    pya.Macro(macro).run()  # pylint: disable=undefined-variable
    pya.CellView.active().layout().write(output_file)  # pylint: disable=undefined-variable


def die(msg, code=1):
    print(f"ERROR: {msg}", flush=True)
    sys.exit(code)


def main(argv):
    import klayout.db as db  # pylint: disable=import-outside-toplevel

    if len(argv) != 9:
        die("usage: fill_windowed.py <klayout> <macro.lym> <in.gds> <out.gds> <work dir> "
            "<window um> <margin um> <jobs>", 2)
    klayout, macro, src, out, work = argv[1:6]
    window, margin, jobs = float(argv[6]), float(argv[7]), int(argv[8])
    if window <= 0 or margin < 6.5 or jobs < 1:
        die("window must be > 0, margin >= 6.5 um (keep-out 1.5 + fill cell 5), jobs >= 1", 2)
    work = pathlib.Path(work)
    work.mkdir(parents=True, exist_ok=True)
    t0 = time.time()

    text = pathlib.Path(macro).read_text()
    if text.count(FILL_AREA) != 1:
        die(f"{macro} no longer has exactly one '{FILL_AREA}': re-check this script against it")
    patched = work / "sg13g2_filler_ActGatP.window.lym"
    patched.write_text(text.replace(FILL_AREA, f"cellframe1 = source.input({MARKER[0]}, {MARKER[1]})"))

    layout = db.Layout()
    layout.read(src)
    top = layout.top_cell()
    dbu = layout.dbu
    seal = layout.find_layer(39, 0)
    if seal is None:
        die("no EdgeSeal (39/0) layer: the fill area is the seal ring's hole")
    if layout.find_layer(*MARKER) is not None:
        die(f"layer {MARKER[0]}/{MARKER[1]} already exists; it is needed as the fill-area marker")
    if any(layout.cell(n) is not None for n in MACRO_CELLS):
        die(f"the input already has {' or '.join(MACRO_CELLS)}: Activ/GatPoly fill ran before")
    area = db.Region(top.begin_shapes_rec(seal)).merged().holes()
    if area.is_empty():
        die("the EdgeSeal shapes enclose no area")
    marker = layout.layer(*MARKER)

    # 2. Windows over the fill area, cut out with their margins.
    bbox = area.bbox()
    step, pad = int(round(window / dbu)), int(round(margin / dbu))
    windows = []
    y = bbox.bottom
    while y < bbox.top:
        x = bbox.left
        while x < bbox.right:
            own = db.Box(x, y, min(x + step, bbox.right), min(y + step, bbox.top))
            if not (area & db.Region(own)).is_empty():
                windows.append(own)
            x += step
        y += step
    print(f"fill area {area.bbox().to_dtype(dbu)}: {len(windows)} windows of {window} um, "
          f"{margin} um margin, {jobs} at a time", flush=True)

    opts = db.SaveLayoutOptions()
    for i, own in enumerate(windows):
        cut = own.enlarged(pad, pad)
        ci = layout.clip(top.cell_index(), cut)
        layout.cell(ci).shapes(marker).insert(area & db.Region(cut))
        opts.clear_cells()
        opts.add_cell(ci)
        layout.write(str(work / f"win{i}.gds"), opts)
        layout.prune_cell(ci, -1)
    layout.delete_layer(marker)
    print(f"wrote {len(windows)} windows in {time.time() - t0:.0f} s", flush=True)

    # 3. One KLayout per window, <jobs> at a time.
    env = dict(os.environ, PYTHONUNBUFFERED="1")
    env.pop("KLAYOUT_PATH", None)
    running, failed = {}, []
    pending = list(range(len(windows)))
    while pending or running:
        while pending and len(running) < jobs:
            i = pending.pop(0)
            log = open(work / f"win{i}.log", "w")  # pylint: disable=consider-using-with
            running[i] = (subprocess.Popen(  # pylint: disable=consider-using-with
                [klayout, "-zz", "-rd", f"macro={patched}", "-rd", f"output_file={work / f'win{i}.out.gds'}",
                 "-r", os.path.abspath(__file__), str(work / f"win{i}.gds")],
                stdout=log, stderr=subprocess.STDOUT, env=env), log)
        time.sleep(1)
        for i, (proc, log) in list(running.items()):
            if proc.poll() is None:
                continue
            log.close()
            del running[i]
            text = (work / f"win{i}.log").read_text(errors="replace")
            if proc.returncode != 0 or "ERROR" in text or "Traceback" in text \
                    or not (work / f"win{i}.out.gds").is_file():
                failed.append(i)
                print(f"window {i} failed (exit {proc.returncode}); see {work / f'win{i}.log'}", flush=True)
            done = len(windows) - len(pending) - len(running)
            if done % max(1, len(windows) // 10) == 0 or done == len(windows):
                print(f"windows done: {done}/{len(windows)} after {time.time() - t0:.0f} s", flush=True)
    if failed:
        die(f"{len(failed)} window(s) failed: {failed}")

    # 4. Keep each window's own placements and insert them into the input.
    cells, kept, seen = {}, 0, 0
    for i, own in enumerate(windows):
        win = db.Layout()
        win.read(str(work / f"win{i}.out.gds"))
        for name in MACRO_CELLS:
            src_cell = win.cell(name)
            if src_cell is None:
                continue
            if name not in cells:
                cells[name] = layout.create_cell(name)
                cells[name].copy_shapes(src_cell)
            target = cells[name].cell_index()
            for inst in win.top_cell().each_inst():
                if inst.cell_index != src_cell.cell_index():
                    continue
                for trans in inst.cell_inst.each_trans():
                    seen += 1
                    p = trans.disp
                    if own.left <= p.x < own.right and own.bottom <= p.y < own.top:
                        top.insert(db.CellInstArray(target, trans))
                        kept += 1
        for f in (f"win{i}.gds", f"win{i}.out.gds"):
            (work / f).unlink()
    print(f"fill placements: {kept} kept of {seen} from the windows", flush=True)
    layout.write(out)
    print(f"wrote {out} after {time.time() - t0:.0f} s", flush=True)


if "output_file" in globals() and "macro" in globals():
    worker()
elif __name__ == "__main__":
    main(sys.argv)
