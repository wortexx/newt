#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# One Markdown paragraph on the logo and render outcome for the P&R lane's run
# summary (change chip-artwork, spec ci-pipeline "P&R lane publishes the logo
# GDS and the die render").
#
#   artwork_summary_line.sh <out dir> [proj]
#
# Reads <out dir>/<proj>.sealed.gds.gz, .logo.gds.gz, .logo.log,
# .logo_merge.json, .render.log and render/ (klayout.mk/artistic.mk outputs).

out=$1 proj=${2:-basilisk}
artifact='`basilisk-pnr-artwork`'

# A Python traceback's last exception line says more than its "Traceback" header.
first_error() {
    { grep -E '^[A-Za-z_.]*(Error|Exception): ' "$1" | tail -1
      grep -m1 -E 'ERROR|Error|error:' "$1"; } 2>/dev/null | head -1 | cut -c1-200
}
json() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$1" "$2" 2>/dev/null; }

echo
if [ ! -f "$out/$proj.sealed.gds.gz" ]; then
    echo "**Logo + render:** skipped - no sealed GDS."
    exit 0
fi

if [ -f "$out/$proj.logo.gds.gz" ]; then
    placed=$(json "$out/$proj.logo_merge.json" accepted_pixels)
    rejected=$(json "$out/$proj.logo_merge.json" rejected_pixels)
    if grep -q '^logo artwork: PLACEHOLDER' "$out/$proj.logo.log" 2>/dev/null; then
        art="the placeholder artwork"
    else
        art="\`$(sed -n 's/^logo artwork: //p' "$out/$proj.logo.log" | head -1 | xargs basename 2>/dev/null)\`"
    fi
    logo="logo merged on TopMetal2 from $art: ${placed:-?} features placed, ${rejected:-?} left out next to existing metal"
    if [ -f "$out/render/${proj}_render.jpg" ]; then
        render="render written (plain and with module outlines)"
    elif [ -f "$out/$proj.render.log" ]; then
        render="render failed - $(first_error "$out/$proj.render.log" || true)"
    else
        render="render did not run"
    fi
    echo "**Logo + render:** $logo; $render. Logo GDS and images in $artifact."
else
    echo "**Logo + render:** logo failed - $(first_error "$out/$proj.logo.log" || true). The DRC checked the sealed GDS; no render. Log in $artifact."
fi
