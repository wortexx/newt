#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Full DRC of a (filled) GDS with IHP's run_drc.py, one part per invocation,
# then one waiver summary over every part (change fill-and-signoff-drc,
# design D2/D4).
#
#   drc_full.sh <tech_dir> <gds> <top cell|""> <run dir> <jobs> <net timeout> \
#               <waivers.yaml> [part...]
#
# Parts: every FEOL and BEOL rule table (`--table=<t>`), `main` (forbidden,
# pin, offgrid and angle, then the extra rules sg13g2_maximal), `density` and
# `antenna`. The net-based parts - the nwell and nbulay tables and antenna,
# which build chip-wide connectivity - run last, each under
# `timeout -s KILL <net timeout>`; the others run to completion. At most <jobs>
# parts run at a time. [part...] limits the run to those parts.
#
# Writes <run dir>/<part>/ (the runner's report and logs, part.log,
# part.time), <run dir>/parts.tsv (part, net-based, status ok|failed|timeout,
# seconds, peak RSS kB, report) and <run dir>/drc-summary.txt. The exit status
# is the summary's: 1 when a non-net-based part failed or an item is not
# waived, 0 otherwise (a timed-out net-based part alone is 0); 2 on bad input.

set -uo pipefail

tech_dir=$1 gds=$2 top=$3 run_dir=$4 jobs=$5 net_timeout=$6 waivers=$7
shift 7
scripts=$(cd "$(dirname "$0")" && pwd)
runner="$tech_dir/tech/drc/run_drc.py"
decks="$tech_dir/tech/drc/rule_decks"

for f in "$gds" "$runner" "$waivers"; do
    [[ -f "$f" ]] || { echo "ERROR: not found: $f" >&2; exit 2; }
done
# run_drc.py builds a shell command line from these (as croc's run_drc.sh notes).
for v in "$gds" "$run_dir" ${top:+"$top"}; do
    [[ "$v" =~ ^[A-Za-z0-9_./:@%+,=-]+$ ]] || { echo "ERROR: unsupported characters in: $v" >&2; exit 2; }
done
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || { echo "ERROR: jobs must be a positive integer: $jobs" >&2; exit 2; }
[[ "$net_timeout" =~ ^[0-9]+(\.[0-9]+)?[smhd]?$ ]] ||
    { echo "ERROR: net timeout must be a timeout(1) duration such as 8h: $net_timeout" >&2; exit 2; }

# Table names as run_drc.py derives them: the file stem after its two number
# fields (5_1_nwell.drc -> nwell), so a new table in a later deck joins here.
tables() {
    local f stem
    for f in "$decks/$1"/*.drc; do
        stem=$(basename "$f" .drc)
        if [[ "$stem" =~ ^[^_]+_[^_]+_(.+)$ ]]; then echo "${BASH_REMATCH[1]}"; else echo "$stem"; fi
    done | sort
}
shopt -s nullglob
mapfile -t feol < <(tables feol)
mapfile -t beol < <(tables beol)
shopt -u nullglob
if (( ${#feol[@]} == 0 || ${#beol[@]} == 0 )); then
    echo "ERROR: no rule tables in $decks/feol or $decks/beol" >&2
    exit 2
fi
NET_TABLES=" nwell nbulay "

# name|net|runner options
all_parts=()
for t in "${feol[@]}" "${beol[@]}"; do
    [[ "$NET_TABLES" == *" $t "* ]] || all_parts+=("$t|no|--table=$t")
done
all_parts+=("main|no|--no_feol --no_beol --no_density")
all_parts+=("density|no|--density_only")
for t in "${feol[@]}"; do
    [[ "$NET_TABLES" == *" $t "* ]] && all_parts+=("$t|yes|--table=$t")
done
all_parts+=("antenna|yes|--antenna_only")

parts=()
if (( $# )); then
    for want in "$@"; do
        found=
        for p in "${all_parts[@]}"; do
            [[ "${p%%|*}" == "$want" ]] && { parts+=("$p"); found=1; }
        done
        [[ -n "$found" ]] || { echo "ERROR: unknown DRC part: $want (parts: $(for p in "${all_parts[@]}"; do printf '%s ' "${p%%|*}"; done))" >&2; exit 2; }
    done
else
    parts=("${all_parts[@]}")
fi

rm -rf "${run_dir:?}"
mkdir -p "$run_dir"
run_dir=$(cd "$run_dir" && pwd)

run_part() {
    local name=$1 net=$2 opts=$3 dir="$run_dir/$1" rc status secs rss report
    mkdir -p "$dir"
    # shellcheck disable=SC2206  # opts is a fixed, space-separated option list
    local cmd=(python3 "$runner" --path="$gds" --run_dir="$dir" --run_mode=deep --mp=1 $opts)
    [[ -n "$top" ]] && cmd+=(--topcell="$top")
    # GNU timeout signals its whole process group, so it reaches the klayout
    # child that run_drc.py starts. KILL, not TERM: klayout survives TERM, and
    # once run_drc.py has exited on it, timeout would never escalate - the
    # orphaned klayout would keep its memory until the job ends. A timed-out
    # part's result is discarded anyway.
    [[ "$net" == yes ]] && cmd=(timeout -s KILL "$net_timeout" "${cmd[@]}")
    "$scripts/measure.sh" "$dir/part.time" "${cmd[@]}" > "$dir/part.log" 2>&1
    rc=$?
    read -r secs rss < "$dir/part.time" 2>/dev/null || { secs=0 rss=0; }
    shopt -s nullglob
    local reports=("$dir"/*.lyrdb)
    shopt -u nullglob
    report=-
    # run_drc.py exits 1 on any item at all, so its status says little: a
    # part is ok when it left exactly one report and no Python exception.
    if [[ "$net" == yes ]] && (( rc == 124 || rc == 137 )); then
        status=timeout
    elif (( rc <= 1 )) && (( ${#reports[@]} == 1 )) &&
         ! grep -Eq 'Traceback|generated an exception' "$dir/part.log"; then
        status=ok report=${reports[0]}
    else
        status=failed
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$net" "$status" "${secs%.*}" "$rss" "$report" > "$dir/part.row"
    echo "drc-full: $name $status after ${secs%.*}s (exit $rc, peak ${rss} kB)"
    [[ "$status" == failed ]] && tail -5 "$dir/part.log" | sed "s/^/  $name: /"
    return 0
}

echo "drc-full: ${#parts[@]} parts on $gds${top:+ ($top)}, $jobs at a time, net-based limit $net_timeout"
# Two phases: every part that must finish, then the net-based ones.
for phase in no yes; do
    for p in "${parts[@]}"; do
        IFS='|' read -r name net opts <<< "$p"
        [[ "$net" == "$phase" ]] || continue
        while (( $(jobs -rp | wc -l) >= jobs )); do wait -n; done
        if [[ "$net" == yes ]]; then
            echo "drc-full: start $name (net-based, limit $net_timeout)"
        else
            echo "drc-full: start $name"
        fi
        run_part "$name" "$net" "$opts" &
    done
    wait
done

tsv="$run_dir/parts.tsv"
printf 'part\tnet\tstatus\tseconds\tpeak_rss_kb\treport\n' > "$tsv"
reports=()
for p in "${parts[@]}"; do
    name=${p%%|*} net=$(cut -d'|' -f2 <<< "$p")
    if [[ -f "$run_dir/$name/part.row" ]]; then
        cat "$run_dir/$name/part.row" >> "$tsv"
        r=$(cut -f6 "$run_dir/$name/part.row")
        [[ "$r" != - ]] && reports+=("$r")
    else
        printf '%s\t%s\tfailed\t0\t0\t-\n' "$name" "$net" >> "$tsv"
    fi
done

python3 "$scripts/drc_summary.py" --check full --parts "$tsv" --gds "$gds" \
    --waivers "$waivers" --out "$run_dir/drc-summary.txt" ${reports[@]+"${reports[@]}"}
