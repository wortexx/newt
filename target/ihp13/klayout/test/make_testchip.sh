#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Build the fill/full-DRC test layout (change fill-and-signoff-drc, task 1.1):
#
#   make_testchip.sh <klayout> <tech_dir> <stdcell.gds> <out dir>
#
# Writes <out dir>/testchip.gds.gz (top signoff_test, no seal ring: the
# negative case for fill) and <out dir>/testchip.sealed.gds.gz (top
# signoff_test_sealed: the chip inside a 300 x 300 um IHP seal ring, made by
# the same scripts as `make seal`).

set -euo pipefail

klayout=$1 tech_dir=$2 stdcell=$3 out=$4
here=$(cd "$(dirname "$0")" && pwd)
scripts="$here/../scripts"
mkdir -p "$out"

"$klayout" -b -rd stdcell_gds="$stdcell" -rd out_file="$out/testchip.gds.gz" -r "$here/make_testchip.py"

tech_root=$(cd "$tech_dir/../../.." && pwd)
n=${GIT_CONFIG_COUNT:-0}
export "GIT_CONFIG_KEY_$n=safe.directory" "GIT_CONFIG_VALUE_$n=$tech_root"
export GIT_CONFIG_COUNT=$((n + 1))

# Chip at the origin, 200 x 200 um; ring 300 x 300 um, so a 50 um margin.
"$klayout" -b -rd tech_dir="$tech_dir" -rd width=300 -rd height=300 \
    -rd output="$out/testchip_ring.gds.gz" -r "$scripts/seal_ring.py"
"$klayout" -b -rd chip_gds="$out/testchip.gds.gz" -rd seal_gds="$out/testchip_ring.gds.gz" \
    -rd design_name=signoff_test -rd dx=50 -rd dy=50 \
    -rd out_file="$out/testchip.sealed.gds.gz" -r "$scripts/merge_seal.py"
