#!/usr/bin/env bash
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Run a command and record its wall time and peak memory (change
# fill-and-signoff-drc, design D1/D2).
#
#   measure.sh <stats file> <command> [args...]
#
# Writes "<seconds> <peak RSS kB>" to <stats file> and exits with the
# command's status. Peak RSS is that of the largest process in the tree that
# was waited for (GNU time's %M); a process killed together with its parent is
# not counted. Uses GNU time when the image has it, else Python's rusage.

set -uo pipefail

stats=$1
shift
if [[ -x /usr/bin/time ]]; then
    /usr/bin/time -f '%e %M' -o "$stats.raw" "$@"
    rc=$?
    # A command killed by a signal gets a "Command terminated" line first.
    tail -1 "$stats.raw" > "$stats" 2>/dev/null
    rm -f "$stats.raw"
    exit $rc
fi
exec python3 -c '
import resource, subprocess, sys, time
t = time.time()
rc = subprocess.call(sys.argv[2:])
with open(sys.argv[1], "w") as f:
    f.write(f"{time.time() - t:.2f} {resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss}\n")
sys.exit(rc if rc >= 0 else 128 - rc)
' "$stats" "$@"
