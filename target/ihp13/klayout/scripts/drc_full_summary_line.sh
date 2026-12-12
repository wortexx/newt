#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Markdown lines on fill and full DRC for the signoff lane's run summary
# (change fill-and-signoff-drc, design D4/D5; the full-DRC variant of
# drc_summary_line.sh).
#
#   drc_full_summary_line.sh <fill dir> <drc-full dir> [artifact name]
#
# <fill dir> holds fill-summary.txt (fill.sh); <drc-full dir> holds parts.tsv
# and drc-summary.txt (drc_full.sh). Either may be missing: the line says so.

fill_dir=$1 drc_dir=$2 artifact="\`${3:-basilisk-signoff}\`"
fill_sum="$fill_dir/fill-summary.txt"
tsv="$drc_dir/parts.tsv"
summary="$drc_dir/drc-summary.txt"

echo
if [ ! -f "$fill_sum" ]; then
    echo "**Fill:** not run here."
elif grep -q '^filled: ' "$fill_sum"; then
    echo "**Fill:** done."
    echo
    grep -E '^pass ' "$fill_sum" | sed 's/^/- /'
else
    echo "**Fill:** **failed** - $(grep -m1 '^ERROR' "$fill_sum" | cut -c1-200). Logs in $artifact."
fi

echo
if [ ! -f "$tsv" ]; then
    echo "**Full DRC:** not run."
    exit 0
fi
count() { awk -F'\t' -v s="$1" 'NR > 1 && $3 == s' "$tsv" | wc -l | tr -d ' '; }
ok=$(count ok) failed=$(count failed) timeout=$(count timeout)
timed=$(awk -F'\t' 'NR > 1 && $3 == "timeout" {printf "%s%s", sep, $1; sep=", "}' "$tsv")
failed_names=$(awk -F'\t' 'NR > 1 && $3 == "failed" {printf "%s%s", sep, $1; sep=", "}' "$tsv")
parts="$ok ok, $failed failed${failed_names:+ ($failed_names)}, $timeout timed out${timed:+ ($timed)}"
if [ -f "$summary" ] && grep -q '^non-waived: ' "$summary"; then
    n=$(sed -n 's/^non-waived: //p' "$summary" | tail -1)
    w=$(sed -n 's/^waived: //p' "$summary" | tail -1)
    unknown=$(grep -c '^waiver names an unknown rule' "$summary")
    echo "**Full DRC:** parts $parts; ${w:-?} waived, **$n not waived**, $unknown unknown waiver rule(s)."
    if [ "$n" != 0 ] || [ "$unknown" != 0 ] || [ "$failed" != 0 ]; then
        echo
        echo '```'
        grep -E '^(not waived:|waiver names|part did not finish)' "$summary" | head -15
        echo '```'
    fi
    echo
    echo "Per-part table and per-rule counts in \`drc-summary.txt\` ($artifact)."
else
    echo "**Full DRC:** parts $parts; no summary - see the logs in $artifact."
fi
