# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

# Description:
# Open-source (Questa-free) simulation lane: builds a Verilator model of the
# digital SoC (iguana_soc, compiled with -D NO_HYPERBUS) and runs it against
# prebuilt riscv test binaries. See
# openspec/changes/archive/2026-10-06-verilator-sim-flow/
# for the design rationale, in particular why the Bender target set here
# differs from the Questa flow's BENDER_SIM_TARGETS.

VERILATOR      ?= verilator
VERILATOR_DIR  := $(realpath $(dir $(realpath $(lastword $(MAKEFILE_LIST)))))
VERILATOR_BUILD:= $(VERILATOR_DIR)/build
# The harness: newt_verilator_top wraps iguana_soc; newt_verilator_chip_top
# wraps the padded iguana_chip with the sg13g2_io pad models and board pulls
# (change public-io-ring; `make ig-sim-verilator-chip`). Each top builds into
# its own object directory and file list.
VERILATOR_TOP  ?= newt_verilator_top
VERILATOR_OBJ  := $(VERILATOR_DIR)/obj_dir$(if $(filter-out newt_verilator_top,$(VERILATOR_TOP)),_$(VERILATOR_TOP))

# Bender target set for the Verilator lane: RTL + IHP13 tech wrappers, no
# `simulation`/`test` targets. Those targets also gate Cheshire's own vendor
# sim models (SPI flash / I2C EEPROM used by vip_cheshire_soc, fetched from
# an external, partially non-free source) which this DUT does not instantiate
# and does not want to depend on. Reuses BENDER_SYNTH_TARGETS (rtl + project
# targets) already defined by iguana.mk.
VERILATOR_BENDER_TARGETS := $(BENDER_SYNTH_TARGETS)

# The functional (behavioral) models for the IHP13 SRAM/stdcell/pad macros
# that target/ihp13/src/tc_sram.sv unconditionally instantiates. Normally
# reached via Bender's `all(ihp13, simulation)` target, but pulled in here as
# a fixed, hand-picked file list (see VERILATOR_BENDER_TARGETS note above)
# instead of via `-t simulation`. Keep this list in sync with the
# `all(ihp13, simulation)` block in Bender.yml if that block ever changes.
VERILATOR_IHP13_SIM_MODELS := \
  $(IG_ROOT)/target/ihp13/src/mc_delay/delay_line_D4_O1_6P000.behav.sv \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_stdcell/verilog/sg13g2_stdcell.v \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/verilog/RM_IHPSG13_1P_core_behavioral_bm_bist.v \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/verilog/RM_IHPSG13_1P_64x64_c2_bm_bist.v \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/verilog/RM_IHPSG13_1P_256x48_c2_bm_bist.v \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/verilog/RM_IHPSG13_1P_256x64_c2_bm_bist.v \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/verilog/RM_IHPSG13_1P_512x64_c2_bm_bist.v \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/verilog/RM_IHPSG13_1P_1024x64_c2_bm_bist.v \
  $(IG_ROOT)/target/ihp13/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref/sg13g2_sram/verilog/RM_IHPSG13_1P_2048x64_c2_bm_bist.v \
  $(IG_ROOT)/target/ihp13/pdk/sg13g2_io/verilog/sg13g2_io.v

VERILATOR_FLIST := $(VERILATOR_BUILD)/flist.verilator$(if $(filter-out newt_verilator_top,$(VERILATOR_TOP)),.$(VERILATOR_TOP)).f

# Files pulled in by Bender's default (untargeted) source lists that this
# design never instantiates and that Verilator cannot parse at all - not a
# lint waiver (nothing here is elaborated), just excluded from the file list.
# `tech_cells_generic`'s deprecated `pad_functional.sv` uses Verilog-1995
# gate primitives (`rpmos`); this project's own IHP13 pad wrapper
# (target/ihp13/src/mc_pad.sv) is used instead, and pad_functional's module
# is confirmed unreferenced anywhere in this design's hierarchy.
VERILATOR_EXCLUDE_PATTERN := tech_cells_generic-[^/]*/src/deprecated/pad_functional\.sv$$

# CVA6's `wt_axi_adapter.sv` zero-extends physical addresses with
# `{{AxiAddrWidth-PLEN{1'b0}}, paddr}`. With this config the replication count
# is negative, and that crashes Verilator 5.050 (`Internal Error:
# ../V3Number.h:242`). The flist swaps in a copy with the pickle's existing
# `wt_axi_adapter2.patch` applied (plain assignment, same truncation the
# synthesis netlist gets). The copy lives under build/ only, so the CVA6
# checkout, the Questa compile script and the pickle input are untouched.
# `patch` exits non-zero if a hunk stops matching after a CVA6 bump, and the
# grep below fails the rule if the flist no longer names the original file.
VERILATOR_WT_AXI_PATCH   := $(IG_ROOT)/target/ihp13/pickle/patches/morty/wt_axi_adapter2.patch
VERILATOR_WT_AXI_PATCHED := $(VERILATOR_BUILD)/patched/wt_axi_adapter.sv
VERILATOR_WT_AXI_ORIG    := cva6-[^/]*/core/cache_subsystem/wt_axi_adapter\.sv

# `FUNCTIONAL` matches the guard the IHP13 SRAM/pad behavioral models use to
# enable their simulation-only bodies (mirrors the `all(ihp13, simulation)`
# Bender.yml block); `NO_HYPERBUS` takes iguana_soc's own escape hatch to tie
# off the hyperbus controller instead of instantiating it (see design.md D1 -
# this DUT does not exercise hyperbus/DRAM). Deliberately no explicit
# `VERILATOR` define: Verilator predefines it itself, and redefining it here
# only produces a harmless-but-noisy REDEFMACRO warning. Deliberately no
# `SYNTHESIS` define either: several common_cells files gate simulation-only
# checks on `` `ifndef SYNTHESIS `` and must stay active for a functional sim.
$(VERILATOR_FLIST): Bender.yml Bender.lock $(VERILATOR_DIR)/src/$(VERILATOR_TOP).sv $(VERILATOR_DIR)/verilator.vlt $(VERILATOR_WT_AXI_PATCH)
	@mkdir -p $(@D) $(dir $(VERILATOR_WT_AXI_PATCHED))
	@echo '$(VERILATOR_DIR)/verilator.vlt' > $@.tmp
	$(BENDER) script verilator --no-default-target -D FUNCTIONAL -D NO_HYPERBUS \
		$(foreach t,$(VERILATOR_BENDER_TARGETS),-t $(t)) \
		| grep -Ev '$(VERILATOR_EXCLUDE_PATTERN)' >> $@.tmp
	@orig=$$(grep -E '$(VERILATOR_WT_AXI_ORIG)$$' $@.tmp) || \
		{ echo "error: wt_axi_adapter.sv not found in the Verilator file list" >&2; exit 1; }; \
	patch -s -o $(VERILATOR_WT_AXI_PATCHED) "$$orig" < $(VERILATOR_WT_AXI_PATCH) && \
	sed -i.bak "s|^$$orig\$$|$(VERILATOR_WT_AXI_PATCHED)|" $@.tmp && rm -f $@.tmp.bak
	@for f in $(VERILATOR_IHP13_SIM_MODELS); do echo "$$f" >> $@.tmp; done
	@echo '$(VERILATOR_DIR)/src/$(VERILATOR_TOP).sv' >> $@.tmp
	@mv $@.tmp $@

.PHONY: ig-verilator-flist
ig-verilator-flist: $(VERILATOR_FLIST)

VERILATOR_TB_SRCS := $(VERILATOR_DIR)/src/newt_tb.cpp
VERILATOR_MODEL   := $(VERILATOR_OBJ)/V$(VERILATOR_TOP)

# `--timing` tolerates the `#delay`s in the IHP13 behavioral tech models
# without needing sed-level RTL surgery (see design.md D3). `-Wno-fatal`
# only changes whether *warnings* affect exit status - genuine `%Error`-class
# issues (like the one this file's verilator.vlt waives) stay fatal. Left
# unwaived: ~29 UNOPTFLAT warnings in common_cells' CDC 4-phase handshake
# logic - the canonical, functionally-harmless Verilator warning for
# intentional CDC synchronizer feedback loops (see design.md Risks).
# `OBJCACHE=` disables Verilator's generated Makefile default of shelling
# out to `ccache`, which the newt-eda image does not have (found the same
# way the gawk/unzip gap was in Phase 1: the tool the flow silently depends
# on, not one the smoke test or Verilator's own presence check caught) -
# this overrides it rather than adding a build-only tool to the image.
#
# The guard refuses to verilate stock CVA6 package parameters: `ig-hw-cva6`
# rewrites $(IG_CVA6_PKG_FILE) in the CVA6 checkout in place (saving the
# pristine copy as `.orig`), and nothing else applies it, so a fresh checkout
# would otherwise build a model with e.g. a different scoreboard depth (which
# also sets the CV-X-IF id width). It is a prerequisite, not a dependency on
# the phony `ig-hw-cva6`, so re-applying the config rebuilds the model but
# changing BINARY does not.
$(VERILATOR_MODEL): $(VERILATOR_FLIST) $(VERILATOR_TB_SRCS) $(IG_CVA6_PKG_FILE)
	@if [ ! -f $(IG_CVA6_PKG_FILE).orig ] || cmp -s $(IG_CVA6_PKG_FILE).orig $(IG_CVA6_PKG_FILE); then \
		echo "error: CVA6 config not applied - run 'make ig-hw-cva6' (or ig-hw-all) first" >&2; \
		exit 1; \
	fi
	$(VERILATOR) --cc --exe --build --timing -Wno-fatal \
		-f $(VERILATOR_FLIST) --top-module $(VERILATOR_TOP) \
		--Mdir $(VERILATOR_OBJ) -o V$(VERILATOR_TOP) \
		-CFLAGS "-O2 -DVTOP=V$(VERILATOR_TOP)" -MAKEFLAGS "OBJCACHE=" \
		$(VERILATOR_TB_SRCS)

.PHONY: ig-verilator-model
ig-verilator-model: $(VERILATOR_MODEL)

# Run configuration, overridable from the command line, e.g.:
#   make ig-sim-verilator BINARY=sw/tests/other.spm.elf
# Mirrors the Questa flow's SIM_PRE_COMPILE defaults (BOOTMODE 0 / PRELMODE 0
# / helloworld.spm.elf), but as plain Make variables instead of a Tcl string
# that has to be hand-edited to switch modes.
BINARY          ?= $(CHS_ROOT)/sw/tests/helloworld.spm.elf
BOOTMODE        ?= 0
PRELMODE        ?= 0
TIMEOUT_CYCLES  ?= 20000000

.PHONY: ig-sim-verilator
ig-sim-verilator: $(VERILATOR_MODEL)
	$(VERILATOR_MODEL) +BINARY=$(BINARY) +BOOTMODE=$(BOOTMODE) +PRELMODE=$(PRELMODE) \
		+TIMEOUT_CYCLES=$(TIMEOUT_CYCLES)

# SHA-3 cycle benchmarks on the model (change verilator-bench-crosscheck):
# sha3_bench.spm (warm caches) and sha3_bench_long.spm (message evicted from
# the D-cache), run in parallel, one <test>/run.log each plus a MANIFEST in
# BENCH_OUT, in the layout scripts/sha3_eval.py and scripts/sha3_crosscheck.py
# read. BENCH_ELF_DIR selects the binaries: the fresh build by default, or an
# Xcelium bundle's elf/ to run the very ELFs behind the reported figures. It
# is not a model prerequisite, so changing it never rebuilds the model.
# Budgets are ~2x the measured lengths (28.11M and 18.35M sys-clock cycles on
# the b1fa596 ELFs): enough headroom, without hours of a hung run under
# emulation (~2.2k cycles/s on Apple silicon, ~31k natively).
BENCH_ELF_DIR                 ?= $(IG_ROOT)/sw/tests
BENCH_OUT                     ?= $(IG_ROOT)/target/verilator/out/bench
BENCH_TIMEOUT_sha3_bench      ?= 60000000
BENCH_TIMEOUT_sha3_bench_long ?= 40000000

.PHONY: ig-sim-verilator-bench
ig-sim-verilator-bench: $(VERILATOR_MODEL)
	cd $(IG_ROOT) && MODEL=$(VERILATOR_MODEL) ELF_DIR=$(abspath $(BENCH_ELF_DIR)) \
		OUT=$(abspath $(BENCH_OUT)) \
		TIMEOUT_sha3_bench=$(BENCH_TIMEOUT_sha3_bench) \
		TIMEOUT_sha3_bench_long=$(BENCH_TIMEOUT_sha3_bench_long) \
		VERILATOR=$(VERILATOR) BENDER=$(BENDER) \
		bash $(VERILATOR_DIR)/scripts/run-bench.sh

# The same run on the padded chip (change public-io-ring): newt_verilator_chip_top
# wraps iguana_chip with the sg13g2_io pad models and the board pulls, and boots
# through the pulled-down boot-mode pins.
.PHONY: ig-sim-verilator-chip
ig-sim-verilator-chip:
	$(MAKE) ig-sim-verilator VERILATOR_TOP=newt_verilator_chip_top
