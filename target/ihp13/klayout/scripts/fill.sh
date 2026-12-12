#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Metal, TopMetal and Activ/GatPoly fill of a finished GDS with IHP's own
# KLayout filler (change fill-and-signoff-drc, design D1).
#
#   fill.sh <klayout> <tech_dir> <in.gds.gz> <out.gds.gz> <work dir> \
#           [<window um> [<jobs>]]
#
# <tech_dir> is the fetched .../ihp-sg13g2/libs.tech/klayout. Three passes, one
# layer group each: Metal and TopMetal run the tech's scripts/filler.py as it
# is; ActGatP runs IHP's ActGatP macro window by window through
# fill_windowed.py (<window um> squares, default 500, <jobs> at a time,
# default 8), because flat it peaked at 124 GiB on the full die (design D1).
# Writes per pass to <work dir>: fill-<pass>.log and
# fill-<pass>.time ("<seconds> <peak RSS kB>"). fill-summary.txt gives the
# runtime, peak memory (for ActGatP, of its largest single process, not the
# sum over windows running at once) and fill shapes added per layer for each
# pass, and the
# drawing-layer check. Exit 1 when the input has no seal ring (the filler
# fills only inside EdgeSeal), a pass fails, or a non-fill layer changed;
# 2 on bad input.

set -uo pipefail

klayout=$1 tech_dir=$2 in=$3 out=$4 work=$5 window_um=${6:-500} jobs=${7:-8}
scripts=$(cd "$(dirname "$0")" && pwd)
filler="$tech_dir/tech/scripts/filler.py"

for f in "$in" "$filler"; do
    [[ -f "$f" ]] || { echo "ERROR: not found: $f" >&2; exit 2; }
done
case "$out" in
    *.gds.gz | *.gds) ;;
    *) echo "ERROR: output must be .gds or .gds.gz: $out" >&2; exit 2 ;;
esac
[[ "$window_um" =~ ^[0-9]+(\.[0-9]+)?$ && "$window_um" != 0 ]] || { echo "ERROR: window size must be a positive number of um: $window_um" >&2; exit 2; }
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "ERROR: jobs must be a positive integer: $jobs" >&2; exit 2; }

# filler.py finds the macros through PDK_ROOT/PDK. No -n sg13g2 and no
# KLAYOUT_PATH: the macros address layers by number, and the tech's autorun
# would load the PCell library, which needs Python packages newt-eda lacks.
tech_dir=$(cd "$tech_dir" && pwd)
export PDK_ROOT=${tech_dir%/ihp-sg13g2/libs.tech/klayout}
export PDK=ihp-sg13g2
unset KLAYOUT_PATH
# Python's output reaches the log even when the kernel kills a pass.
export PYTHONUNBUFFERED=1
[[ -d "$PDK_ROOT/$PDK/libs.tech/klayout/tech/macros" ]] ||
    { echo "ERROR: $tech_dir is not <root>/ihp-sg13g2/libs.tech/klayout" >&2; exit 2; }

rm -rf "${work:?}"
mkdir -p "$work"
rm -f "$out"
summary="$work/fill-summary.txt"
{
    echo "fill: $in -> $out"
    echo "filler: $filler (ActGatP windowed: $window_um um windows, $jobs at a time)"
} > "$summary"

echo "fill: reading $in"
python3 "$scripts/gds_stats.py" stats "$in" "$work/fill-input.json" || exit 2
seal=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["edge_seal"])' "$work/fill-input.json")
if [[ "$seal" == 0 ]]; then
    echo "ERROR: $in has no seal ring (no EdgeSeal 39/0 shapes): IHP's filler fills only inside it - fill the sealed or logo GDS" | tee -a "$summary" >&2
    exit 1
fi

# pass name, then the groups it turns off
passes=("Metal no_activ no_topmetal" "TopMetal no_activ no_metal" "ActGatP no_metal no_topmetal")
prev_gds=$in prev_json="$work/fill-input.json"
for i in "${!passes[@]}"; do
    read -r name off1 off2 <<< "${passes[$i]}"
    if (( i == ${#passes[@]} - 1 )); then next="$out"; else next="$work/fill-$name.gds"; fi
    log="$work/fill-$name.log"
    echo "fill: pass $((i + 1))/${#passes[@]} $name -> $next"
    if [[ "$name" == ActGatP ]]; then
        # Margin: the macro's largest keep-out (1.5 um, AFil.i) plus a fill
        # cell (5 um), with room to spare.
        cmd=(python3 "$scripts/fill_windowed.py" "$klayout"
             "$tech_dir/tech/macros/sg13g2_filler_ActGatP.lym" "$prev_gds" "$next"
             "$work/windows" "$window_um" 20 "$jobs")
    else
        cmd=("$klayout" -zz -rd output_file="$next" -rd "$off1" -rd "$off2"
             -r "$filler" "$prev_gds")
    fi
    "$scripts/measure.sh" "$work/fill-$name.time" "${cmd[@]}" > "$log" 2>&1
    rc=$?
    read -r secs rss < "$work/fill-$name.time" 2>/dev/null || secs=? rss=?
    if [[ $rc -ne 0 || ! -s "$next" ]] || grep -Eq '^(ERROR|Error)|Traceback|RuntimeError' "$log"; then
        echo "ERROR: fill pass $name failed (exit $rc) after ${secs}s; see $log" | tee -a "$summary" >&2
        tail -20 "$log" >&2
        exit 1
    fi
    python3 "$scripts/gds_stats.py" stats "$next" "$work/fill-$name.json" > /dev/null || exit 2
    python3 - "$prev_json" "$work/fill-$name.json" "$name" "$secs" "$rss" >> "$summary" <<'EOF'
import json, sys
NAMES = {1: "Activ", 5: "GatPoly", 8: "Metal1", 10: "Metal2", 30: "Metal3", 50: "Metal4",
         67: "Metal5", 126: "TopMetal1", 134: "TopMetal2"}
a, b = (json.load(open(p))["fill_shapes"] for p in sys.argv[1:3])
name, secs, rss = sys.argv[3:6]
added = {int(k): b.get(k, 0) - a.get(k, 0) for k in b}
mem = f"{int(rss) / 1048576:.1f} GB" if rss.isdigit() else "?"
shapes = ", ".join(f"{NAMES.get(k, k)} {n}" for k, n in sorted(added.items()) if n) or "none"
print(f"pass {name}: {secs} s, peak {mem}; fill shapes added: {shapes}")
EOF
    tail -1 "$summary"
    [[ "$prev_gds" == "$in" ]] || rm -f "$prev_gds"
    prev_gds=$next prev_json="$work/fill-$name.json"
done

python3 "$scripts/gds_stats.py" compare "$work/fill-input.json" "$prev_json" 2>&1 | tee -a "$summary"
rc=${PIPESTATUS[0]}
[[ $rc -eq 0 ]] && echo "filled: $out" | tee -a "$summary"
exit $rc
