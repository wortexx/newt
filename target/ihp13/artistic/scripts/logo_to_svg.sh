#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Turn raster artwork into the one-colour vector logo `make logo` reads
# (change chip-artwork). TopMetal2 is one bit per feature, so colour is lost
# anyway; tracing it once keeps the edges clean at any logo size.
#
#   logo_to_svg.sh [--spots] [--stamp] <artwork.png> <logo.svg> [threshold 0-255, default 128] [margin %, default 2]
#
# Flattens transparency onto white, thresholds the luminance (darker than the
# threshold becomes metal), crops to the inked area plus a margin, and traces
# it with potrace. Needs python3 with Pillow (and NumPy/SciPy for --spots) and
# potrace, all in newt-eda.
#
# --spots: small round near-black blobs drawn on a mid-tone fill (the newt's
# spots on its body) would vanish into the metal; cut them out as holes
# instead. Blobs on white, on orange (the eye rings), and long ones (lines)
# are kept as they are.
#
# --stamp: add {{date}} and {{git_revision}} as two lines of text in the
# bottom-right corner, right-aligned inside the margin; ArtistIC fills them in
# at `logo prepare`. Keep that corner of the artwork free.

set -euo pipefail
spots=0 stamp=0
while :; do
    case "${1:-}" in
        --spots) spots=1; shift ;;
        --stamp) stamp=1; shift ;;
        *) break ;;
    esac
done
[ $# -ge 2 ] || { echo "usage: $0 [--spots] [--stamp] <artwork.png> <logo.svg> [threshold] [margin%]" >&2; exit 2; }
in=$1 out=$2 threshold=${3:-128} margin=${4:-2}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

python3 - "$in" "$tmp/logo.pbm" "$threshold" "$margin" "$spots" <<'PY'
import sys
from PIL import Image, ImageOps

src, dst, threshold, margin, spots = (sys.argv[1], sys.argv[2], int(sys.argv[3]),
                                      float(sys.argv[4]), sys.argv[5] == "1")
art = Image.open(src).convert("RGBA")
flat = Image.new("RGBA", art.size, "white")
flat.alpha_composite(art)
ink = flat.convert("L").point(lambda v: 255 if v < threshold else 0)

if spots:
    import numpy as np
    from scipy import ndimage as ndi
    rgb = np.asarray(flat.convert("RGB")).astype(int)
    lum = np.asarray(flat.convert("L")).astype(int)
    # Near black, and not a saturated blue (wordmark letters).
    dark = (lum < 70) & ~(rgb[..., 2] > rgb[..., 0] + 60)
    labels, count = ndi.label(dark)
    holes = np.zeros(lum.shape, dtype=bool)
    found = 0
    for index, box in enumerate(ndi.find_objects(labels), 1):
        comp = labels[box] == index
        area = int(comp.sum())
        h, w = comp.shape
        # Small and roughly round: not letters, outlines or lines.
        if area > 400 or max(h, w) > 3 * min(h, w) or area < 0.4 * h * w:
            continue
        y0, x0 = max(0, box[0].start - 5), max(0, box[1].start - 5)
        window = (slice(y0, box[0].stop + 5), slice(x0, box[1].stop + 5))
        whole = labels[window] == index
        ring = ndi.binary_dilation(whole, iterations=4) & ~whole
        around = rgb[window][ring]
        white = (lum[window][ring] > 230).mean()
        orange = ((around[:, 0] - around[:, 2]) > 120).mean()
        if white < 0.05 and orange < 0.1:
            holes[window] |= ndi.binary_dilation(whole, iterations=1)
            found += 1
    ink = Image.fromarray(np.where(holes, 0, np.asarray(ink)).astype(np.uint8))
    print(f"{src}: {found} spots cut out as holes")

box = ink.getbbox()
if box is None:
    sys.exit(f"{src}: nothing darker than {threshold}")
pad = round(max(box[2] - box[0], box[3] - box[1]) * margin / 100)
ink = ink.crop(box)
ink = ImageOps.expand(ink, border=pad, fill=0)
# PBM: 1 = black = metal.
ImageOps.invert(ink).convert("1").save(dst)
print(f"{src}: {art.size[0]}x{art.size[1]} px, inked area {box}, logo {ink.size[0]}x{ink.size[1]} px")
PY

potrace --svg --turdsize 4 --alphamax 1.0 --opttolerance 0.2 --color '#000000' \
    --output "$out" "$tmp/logo.pbm"

if [ "$stamp" = 1 ]; then
    python3 - "$out" "$margin" <<'PY2'
import re
import sys

path, margin = sys.argv[1], float(sys.argv[2])
svg = open(path).read()
_, _, width, height = (float(v) for v in re.search(r'viewBox="([^"]+)"', svg).group(1).split())
pad = max(width, height) * margin / 100
size = round(height * 0.042)   # cap height ~3% of the logo: ~90 um at 3,000 um
x = width - pad
lines = [("{{date}}", height - pad - 1.25 * size), ("{{git_revision}}", height - pad)]
text = "".join(
    f'<text x="{x:.0f}" y="{y:.0f}" text-anchor="end" font-family="DejaVu Sans Mono" '
    f'font-weight="bold" font-size="{size}" fill="#000000">{value}</text>\n'
    for value, y in lines)
open(path, "w").write(svg.replace("</svg>", text + "</svg>"))
PY2
fi
echo "wrote $out"
