#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Fetch ArtistIC (pulp-platform/artistic, Apache-2.0) at one pinned commit into
# <root> (change chip-artwork, design D1). Croc pins the same commit as a
# submodule; here it is fetched only by the targets that use it.
#
#   fetch_artistic.sh <root> <repo-url> <commit>
#
# Idempotent: a stamp matching <commit> means no network access.

set -euo pipefail

root=$1
repo=$2
rev=$3
stamp="$root/.newt-artistic"

# A container on a host checkout: git refuses a repository owned by another
# user unless it is a safe.directory. Appended to any GIT_CONFIG_* entries
# already set (the P&R lane uses them for its buildroot redirect).
n=${GIT_CONFIG_COUNT:-0}
mkdir -p "$root"
root=$(cd "$root" && pwd)
export "GIT_CONFIG_KEY_$n=safe.directory" "GIT_CONFIG_VALUE_$n=$root"
export GIT_CONFIG_COUNT=$((n + 1))

if [[ -f "$stamp" && "$(cat "$stamp")" == "$rev" ]] &&
   [[ "$(git -C "$root" rev-parse HEAD 2>/dev/null)" == "$rev" ]] &&
   [[ -x "$root/bin/artistic" ]]; then
    echo "ArtistIC up to date: ${rev:0:10} in $root"
    exit 0
fi

if [[ -n "$(ls -A "$root")" ]]; then
    old=$(git -C "$root" rev-parse --verify -q HEAD 2>/dev/null || echo none)
    echo "ArtistIC at $old, pin is $rev: refetching $root"
    rm -rf "${root:?}"
    mkdir -p "$root"
fi

git -C "$root" init -q
git -C "$root" remote add origin "$repo"
git -C "$root" fetch -q --depth 1 origin "$rev"
git -C "$root" -c advice.detachedHead=false checkout -q FETCH_HEAD

head=$(git -C "$root" rev-parse HEAD)
if [[ "$head" != "$rev" ]]; then
    echo "ERROR: fetched $head, pin is $rev" >&2
    exit 1
fi
echo "$rev" > "$stamp"
echo "ArtistIC: ${rev:0:10} in $root"
