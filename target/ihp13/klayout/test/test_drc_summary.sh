#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Waiver-scope checks of drc_summary.py on the test chip (change
# fill-and-signoff-drc, task 3.1). Only the summary runs again; the reports
# come from an earlier run:
#
#   test_drc_summary.sh <sealed.gds.gz> <minimal.lyrdb> <filled.gds.gz> <full contbar.lyrdb>
#
# <minimal.lyrdb> is `drc.sh` on the sealed test chip, <full contbar.lyrdb> the
# contbar part of `drc_full.sh` on its filled version (CntB.a1 in standard
# cells). Exit 0 when every check passes.

set -uo pipefail

sealed=$1 min_rdb=$2 filled=$3 contbar_rdb=$4
here=$(cd "$(dirname "$0")" && pwd)
summary="$here/../scripts/drc_summary.py"
waivers="$here/../drc-waivers.yaml"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0

check() {  # condition result (0 = pass), name - pass the result as `ok=$?` first:
    # a $(...) in the name would reset $? before it is read
    if [[ $1 -eq 0 ]]; then echo "PASS: $2"; else echo "FAIL: $2"; fails=$((fails + 1)); fi
}
waiver() {  # file, cells, rules, checks
    cat "$waivers" > "$1"
    cat >> "$1" <<EOF
  - cells: $2
    rules: $3
    checks: $4
    reason: test
    evidence: test
EOF
}
run() {  # out, check, waivers, gds, reports...
    local out=$1 chk=$2 w=$3 gds=$4
    shift 4
    python3 "$summary" --check "$chk" --gds "$gds" --waivers "$w" --out "$out" "$@" > /dev/null
}
field() { sed -n "s/^$2: //p" "$1" | tail -1; }

# 1. A full-only waiver for a FEOL rule leaves the minimal check unchanged and
#    is not reported as unknown there.
waiver "$tmp/full_only.yaml" '["sg13g2_*"]' '["CntB.a1", "Cnt.a"]' '[full]'
run "$tmp/m0.txt" minimal "$waivers" "$sealed" "$min_rdb"; rc0=$?
run "$tmp/m1.txt" minimal "$tmp/full_only.yaml" "$sealed" "$min_rdb"; rc1=$?
[[ $rc0 -eq $rc1 && "$(field "$tmp/m0.txt" non-waived)" == "$(field "$tmp/m1.txt" non-waived)" ]] &&
    ! grep -q '^waiver names an unknown rule' "$tmp/m1.txt"
ok=$?
check $ok "full-only waiver: minimal result unchanged (exit $rc0 -> $rc1), no unknown rule"

# 2. The same waiver is used by the full check.
run "$tmp/f1.txt" full "$tmp/full_only.yaml" "$filled" "$contbar_rdb"
n=$(grep -E '^CntB\.a1 ' "$tmp/f1.txt" | awk '{print $2, $3, $4}')
read -r total waived open <<< "$n"
[[ -n "$total" && "$total" -gt 0 && "$waived" == "$total" && "$open" == 0 ]]
ok=$?
check $ok "full-only waiver: used by the full check (CntB.a1 total $total, waived $waived)"

# 3. A minimal-scope waiver naming a made-up rule still fails the minimal check.
waiver "$tmp/made_up.yaml" '["delay_line_*"]' '["MadeUp.x"]' '[minimal]'
run "$tmp/m2.txt" minimal "$tmp/made_up.yaml" "$sealed" "$min_rdb"; rc=$?
[[ $rc -eq 1 ]] && grep -q '^waiver names an unknown rule: MadeUp.x' "$tmp/m2.txt"
ok=$?
check $ok "made-up minimal-scope rule: exit $rc, reported as unknown"

# 4. Items in a fill cell or in the logo are never waived, even when a waiver
#    names those cells: by the item's cell, and by location for an item
#    reported at the top inside the logo.
python3 - "$filled" "$tmp/synthetic.lyrdb" <<'EOF'
import sys
import klayout.db as db
import klayout.rdb as rdb
layout = db.Layout()
layout.read(sys.argv[1])
top = layout.top_cell()
logo = layout.cell("basilisk_logo")
it = db.RecursiveInstanceIterator(layout, top)
it.targets = [logo.cell_index()]
logo_box = None
while not it.at_end():
    trans = it.trans() * it.current_inst_element().specific_cplx_trans()
    logo_box = logo.bbox().transformed(trans).to_dtype(layout.dbu)
    it.next()
report = rdb.ReportDatabase("synthetic")
for cell_name, rule, box in (("Met1_S_FILL_CELL", "M1Fil.a", db.DBox(0, 0, 0.5, 0.5)),
                             ("basilisk_logo", "Slt.c.TM2", db.DBox(125, 135, 126, 136)),
                             (top.name, "Slt.c.TM2", logo_box.enlarged(-5, -5))):
    cell = report.cell_by_qname(cell_name) or report.create_cell(cell_name)
    cat = report.category_by_path(rule) or report.create_category(rule)
    item = report.create_item(cell.rdb_id(), cat.rdb_id())
    item.add_value(box)
report.save(sys.argv[2])
EOF
waiver "$tmp/never.yaml" '["basilisk_logo", "*_FILL_CELL*"]' '["Slt.c.TM2", "M1Fil.a"]' '[full]'
run "$tmp/f2.txt" full "$tmp/never.yaml" "$filled" "$tmp/synthetic.lyrdb"; rc=$?
[[ $rc -eq 1 && "$(field "$tmp/f2.txt" non-waived)" == 3 && "$(field "$tmp/f2.txt" waived)" == 0 ]]
ok=$?
check $ok "fill and logo items never waived: exit $rc, non-waived $(field "$tmp/f2.txt" non-waived) of 3"

echo "$fails check(s) failed"
exit $(( fails > 0 ))
