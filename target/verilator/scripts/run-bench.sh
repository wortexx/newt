#!/bin/bash
# Copyright 2026 Kyiv School of Economics.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Runs the SHA-3 cycle benchmarks (sha3_bench.spm, sha3_bench_long.spm) on the
# Verilator model, both in parallel, and writes one <test>/run.log per program
# plus a MANIFEST into OUT, in the layout scripts/sha3_eval.py and
# scripts/sha3_crosscheck.py read (change verilator-bench-crosscheck, D1-D4).
# Every program runs to completion before the verdict, so a failing one still
# leaves both logs and the MANIFEST. Exits non-zero if any program failed.
#
# Called by `make ig-sim-verilator-bench`. Environment:
#   MODEL                    Verilator model executable
#   ELF_DIR                  directory holding the benchmark ELFs
#   OUT                      output directory (recreated per test)
#   TIMEOUT_sha3_bench       sys-clock cycle budget per program
#   TIMEOUT_sha3_bench_long
#   VERILATOR, BENDER        tool commands, for the MANIFEST

set -uo pipefail

TESTS="sha3_bench.spm sha3_bench_long.spm"

sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# Check every input before simulating anything (spec: "Missing benchmark ELF").
missing=0
for t in $TESTS; do
  if [ ! -f "$ELF_DIR/$t.elf" ]; then
    echo "error: benchmark ELF not found: $ELF_DIR/$t.elf" >&2
    missing=1
  fi
done
[ "$missing" = 0 ] || exit 1
if [ ! -x "$MODEL" ]; then
  echo "error: Verilator model not found: $MODEL" >&2
  exit 1
fi

mkdir -p "$OUT"
rm -f "$OUT/MANIFEST"

run() {
  local t=$1 budget_var="TIMEOUT_${1%.spm}"
  local budget=${!budget_var} start rc
  rm -rf "${OUT:?}/$t"
  mkdir -p "$OUT/$t"
  start=$(date +%s)
  "$MODEL" +BINARY="$ELF_DIR/$t.elf" +BOOTMODE=0 +PRELMODE=0 \
    +TIMEOUT_CYCLES="$budget" > "$OUT/$t/run.log" 2>&1
  rc=$?
  echo "$budget $(( $(date +%s) - start )) $rc" > "$OUT/$t/status"
}

echo "run-bench: running $TESTS on $(basename "$MODEL") -> $OUT"
for t in $TESTS; do run "$t" & done
wait

# MANIFEST: the Xcelium bundle's key: value layout (target/xcelium/scripts/
# stage.sh), so sha3_eval.py's provenance printer shows it unchanged; the
# per-test lines sit before `tests:`, which that printer stops at.
dirty=no
[ -z "$(git status --porcelain --untracked-files=no 2>/dev/null)" ] || dirty=yes
fail=0
{
  echo "run_id:           newt-verilator-bench-$(git rev-parse --short HEAD)$([ "$dirty" = yes ] && echo -dirty)"
  echo "commit:           $(git rev-parse HEAD)"
  echo "commit_date:      $(git log -1 --format=%cI HEAD)"
  echo "working_tree:     $([ "$dirty" = yes ] && echo 'DIRTY (uncommitted changes)' || echo clean)"
  echo "bender_lock_sha:  $(sha256 Bender.lock)"
  echo "bender:           $($BENDER --version 2>/dev/null | head -1)"
  echo "host:             $(uname -sm)"
  echo "simulator:        $($VERILATOR --version 2>/dev/null | head -1)"
  echo "elf_dir:          $ELF_DIR"
  for t in $TESTS; do
    read -r budget secs rc < "$OUT/$t/status"
    echo "run.$t:  budget=$budget cycles  wall=${secs} s  exit=$rc"
    [ "$rc" = 0 ] || fail=1
  done
  echo "tests:            (ELFs from elf_dir; compiler not recorded in the ELFs)"
  for t in $TESTS; do
    echo "  - $t.elf  sha256=$(sha256 "$ELF_DIR/$t.elf")"
  done
} > "$OUT/MANIFEST"

for t in $TESTS; do
  read -r budget secs rc < "$OUT/$t/status"
  rm -f "$OUT/$t/status"
  # The verdict line, matched by content: stderr (TIMEOUT, ERROR) is
  # unbuffered and stdout is not, so log order is not print order.
  verdict=$(grep -E -m1 '\[(TB|JTAG)\] (Test |TIMEOUT|ERROR)' "$OUT/$t/run.log")
  echo "run-bench: $t exit=$rc (${secs} s; ${verdict:-no verdict in run.log})"
done
if [ "$fail" != 0 ]; then
  echo "run-bench: FAILED - see $OUT/<test>/run.log" >&2
  exit 1
fi
echo "run-bench: PASSED - results in $OUT"
