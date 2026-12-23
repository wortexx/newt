#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Fetch the OpenRCX extraction rules for SG13G2 that the final stage's
# post-route timing report reads (scripts/pnr/final_timing.tcl; change
# refocus-on-fabricable-chip design D4). The file comes from
# OpenROAD-flow-scripts' ihp-sg13g2 platform at one pinned commit and is
# checked against its SHA-256. It is fetched, not committed: that platform
# directory carries no licence file of its own, so the repository does not
# redistribute it. This mirrors croc's PDK manifest (pinned source, revision
# and digest per file).
#
#   fetch_rcx_rules.sh <dest file> <url> <sha256>
#
# Idempotent: an existing file with the right digest means no network access.
# A wrong digest, from a download or an older file, fails the script, and the
# file is removed. Then the final stage reports "post-route timing not
# computed" instead of extracting with unverified rules.

set -euo pipefail

dest=$1
url=$2
sha=$3

digest() { sha256sum "$1" | cut -d' ' -f1; }

if [[ -f "$dest" && "$(digest "$dest")" == "$sha" ]]; then
    echo "RCX rules: $dest present (sha256 $sha)"
    exit 0
fi

mkdir -p "$(dirname "$dest")"
tmp="$dest.download"
rm -f "$tmp"
echo "RCX rules: fetching $url"
curl -fsSL --retry 3 --retry-delay 5 -o "$tmp" "$url"
got=$(digest "$tmp")
if [[ "$got" != "$sha" ]]; then
    rm -f "$tmp" "$dest"
    echo "ERROR: RCX rules digest mismatch: got $got, want $sha ($url)" >&2
    exit 1
fi
mv "$tmp" "$dest"
echo "RCX rules: $dest (sha256 $sha)"
