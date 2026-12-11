#!/usr/bin/env bash
# Smoke-tests a newt-eda image: confirms every pinned, bumped, or newly added
# tool is on PATH and reports a sane version. Run inside the image, e.g.:
#   docker run --rm -v "$PWD/docker/smoke-test.sh:/smoke-test.sh" \
#     newt-eda:dev bash /smoke-test.sh
# Shared by CI (.github/workflows/docker-image.yml) and manual checks so both
# gate on the same thing (see spec: eda-tooling-image, "All tools present").
set -uo pipefail

fail=0
check() {
  local desc="$1"; shift
  local out
  if out=$("$@" 2>&1); then
    echo "OK   $desc"
  else
    echo "FAIL $desc"
    # Show what actually happened. A bare FAIL with no observed value cost a
    # full CI round-trip to diagnose once already (the composite image had
    # silently been built from a stale yosys layer, so the assertions were
    # right and the image was wrong - indistinguishable without this).
    printf '%s\n' "$out" | head -3 | sed 's/^/       | /'
    fail=1
  fi
}

# Like check, but for "this output must contain that string" assertions, which
# `check` cannot report usefully: the grep that decides them prints nothing.
check_contains() {
  local desc="$1" needle="$2"; shift 2
  local out
  out=$("$@" 2>&1)
  if printf '%s' "$out" | grep -qF -- "$needle"; then
    echo "OK   $desc"
  else
    echo "FAIL $desc - no '$needle' in output of: $*"
    printf '%s\n' "$out" | head -3 | sed 's/^/       | /'
    fail=1
  fi
}

check "yosys"        yosys --version
check "morty"        morty --version
# svase's own --version throws an unhandled cxxopts exception (tries to read
# a required positional "top" argument before checking --version was passed)
# and aborts - a pre-existing bug in this pin, not something we touch. --help
# takes the same early-return path successfully, so use that instead.
check "svase"        svase --help
check "sv2v"         sv2v --version
check "bender"       bender --version
check "openroad"     openroad -version
check "riscv64 gcc"  riscv64-unknown-elf-gcc --version
check "verilator"    verilator --version
check "verible lint" verible-verilog-lint --version
# Flow-support utilities the Makefiles call by name, not EDA tools themselves -
# missing gawk broke a live overnight synth-all run (yosys.mk/openroad.mk pipe
# their logs through `gawk '{ print strftime(...) }'`, which plain awk lacks);
# unzip is used by OpenROAD's checkpoint.tcl. Version-checking the 9 tools
# above never would have caught this.
check "gawk"         gawk --version
check "unzip"        unzip -v
# sgdisk (gdisk): Cheshire's sw.mk builds GPT test images with it. Before
# Cheshire v0.3.1 a missing sgdisk went unnoticed - make ran recipes under
# /bin/sh, where `sgdisk ... &> /dev/null` backgrounds the command and drops
# its exit status. iDMA 0.6's idma.mk sets SHELL := /bin/bash for the whole
# make run, so `make ig-sw-all` now fails outright without it.
check "sgdisk"       sgdisk --version
# GNU time: the full DRC and fill (target/ihp13/klayout/scripts/measure.sh,
# change fill-and-signoff-drc) record each part's peak memory with its %M.
check "GNU time"     /usr/bin/time --version

# KLayout streams the routed DEF to GDS (target/ihp13/klayout/, change
# stream-final-gds). Pinned to the version IHP-Open-PDK pins (docker/all).
# Beyond the version: the stream runs `klayout -b -r` with the pya API and no
# display, so write a GDS that way and check the file exists.
EXPECT_KLAYOUT_VERSION="${EXPECT_KLAYOUT_VERSION:-0.30.5}"
check_contains "klayout version is ${EXPECT_KLAYOUT_VERSION}" "KLayout ${EXPECT_KLAYOUT_VERSION}" \
  klayout -v
kltmp=$(mktemp -d)
cat > "$kltmp/probe.py" <<'EOF'
import pya
ly = pya.Layout()
top = ly.create_cell("TOP")
top.shapes(ly.layer(8, 0)).insert(pya.Box(0, 0, 1000, 1000))
ly.write(out)  # `out` comes from -rd
EOF
check "klayout -b writes a GDS with pya, no display" \
  env -u DISPLAY klayout -b -rd out="$kltmp/probe.gds" -r "$kltmp/probe.py"
check "klayout probe GDS exists" test -s "$kltmp/probe.gds"
# IHP's run_drc.py (target/ihp13/klayout, change seal-and-drc-gds) runs under
# python3 and imports `klayout.db` (the PyPI package) before it starts the
# binary, so the package must be the binary's version and read a GDS on its own.
check_contains "python3 klayout package is ${EXPECT_KLAYOUT_VERSION}" "${EXPECT_KLAYOUT_VERSION}" \
  python3 -c 'import klayout; print(klayout.__version__)'
check_contains "python3 klayout.db reads the probe GDS" "TOP" \
  python3 -c 'import sys, klayout.db as db; ly = db.Layout(); ly.read(sys.argv[1]); print(ly.top_cell().name)' \
  "$kltmp/probe.gds"
# ArtistIC (target/ihp13/artistic, change chip-artwork) calls inkscape to
# rasterize SVG artwork and export outline labels, potrace to trace module
# outlines, and Pillow/img2pdf to compose the render. All run headless.
check "inkscape"     inkscape --version
check "potrace"      potrace --version
check "python3 PIL, img2pdf, numpy, scipy, shapely" python3 -c 'import PIL, img2pdf, numpy, scipy, shapely'
printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect x="8" y="8" width="48" height="48"/></svg>' \
  > "$kltmp/probe.svg"
check "inkscape exports SVG to PNG, no display" \
  env -u DISPLAY inkscape "$kltmp/probe.svg" --export-filename="$kltmp/probe.png"
check "inkscape probe PNG exists" test -s "$kltmp/probe.png"
rm -rf "$kltmp"

# Python modules the flow's RTL generators import at `make ig-hw-all` time
# (register_interface/opentitan regtool: hjson, mako, yaml, tabulate; iDMA
# 0.6's gen_idma.py: flatdict). A missing one fails hardware generation
# minutes into a run - flatdict was found missing that way when Cheshire moved
# to v0.3.1 (openspec/changes/bump-cheshire-v0-3-1).
for mod in hjson mako yaml tabulate flatdict; do
  check "python3 import $mod" python3 -c "import $mod"
done

# Yosys is upstream now, pinned by release tag in docker/yosys/Dockerfile
# (openspec/changes/upgrade-yosys-upstream). Three assertions beyond "it runs",
# because the flow depends on specific yosys features that a version bump or a
# wrong build configuration could silently drop:
#
#  - the exact pinned version, so a moving/stale layer cannot pass unnoticed
#  - `abc -liberty_args`, which yosys_synthesis.tcl passes as "-S 20 -G 3".
#    This was the reason the flow ran a custom fork until v0.66 landed the
#    same option upstream (PR #5721); if upstream ever renames it, the synth
#    script breaks at ABC time, ~2 h into a run, instead of here.
#  - `read_slang`, the built-in slang SystemVerilog frontend (v0.67+). Nothing
#    in the flow reads it *yet* - it is the prerequisite the Phase 8 frontend
#    work depends on, so the image must not regress to a yosys without it.
#    Must resolve with no `-m`/`plugin -i`, i.e. genuinely built in.
EXPECT_YOSYS_VERSION="${EXPECT_YOSYS_VERSION:-0.69}"
check_contains "yosys version is ${EXPECT_YOSYS_VERSION}" "Yosys ${EXPECT_YOSYS_VERSION}" \
  yosys --version
check_contains "yosys abc has -liberty_args" "-liberty_args" \
  yosys -p "help abc"

# read_slang needs its own shape of assertion. `yosys -p 'help <unknown>'`
# EXITS 0 - kernel/register.cc logs "No such command or cell type" with log()
# rather than log_error() - so testing the exit status here passes against any
# yosys ever built, including one with no slang frontend at all. That false
# pass is not hypothetical: it reported OK against a stale 0.40 image in the
# same run where the two assertions above correctly failed. Assert on the
# absence of that message instead.
slang_help=$(yosys -p "help read_slang" 2>&1)
if printf '%s' "$slang_help" | grep -qF "No such command"; then
  echo "FAIL yosys read_slang is built in - yosys does not know the command"
  printf '%s\n' "$slang_help" | head -3 | sed 's/^/       | /'
  fail=1
else
  echo "OK   yosys read_slang is built in"
fi

# Zknh toolchain probe (spec: eda-tooling-image, "Zknh toolchain support")
tmpdir=$(mktemp -d)
printf 'int main(void) { return 0; }\n' > "$tmpdir/probe.c"
if riscv64-unknown-elf-gcc -march=rv64gc_zknh -mabi=lp64d \
    -o "$tmpdir/probe.elf" "$tmpdir/probe.c" >/dev/null 2>&1; then
  echo "OK   riscv64 gcc -march=rv64gc_zknh"
else
  echo "FAIL riscv64 gcc -march=rv64gc_zknh"
  fail=1
fi
rm -rf "$tmpdir"

exit "$fail"
