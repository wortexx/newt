# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Chip finishing with KLayout (docs/infra-plan.md Phase 19). Stage A, change
# stream-final-gds: stream the routed DEF to GDS.
#
#   make gds                         # the flow's own openroad/out/basilisk.final.def
#   make gds GDS_DEF=/path/to/basilisk.final.def   # e.g. a P&R lane artifact
#
# Writes out/$(PROJ_NAME).gds.gz and out/$(PROJ_NAME).stream.log here. Every
# cell has geometry, the pad ring included (Phase 19 Stage C, change
# public-io-ring): the IO library's GDS comes with `make drc-tech`, which the
# stream runs first.
#
# Stage B, change seal-and-drc-gds: seal ring and minimal DRC with IHP's
# KLayout tech from a newer IHP-Open-PDK commit (the PDK submodule's views stay).
#
#   make drc-tech                    # fetch the pinned KLayout tech (once)
#   make seal [SEAL_MARGIN=42]       # out/$(PROJ_NAME).sealed.gds.gz, top <top>_sealed
#   make drc [DRC_JOBS=1]            # minimal DRC of the sealed GDS -> out/drc-minimal/
#   make drc DRC_GDS=out/$(PROJ_NAME).logo.gds.gz DRC_TOP=$(PROJ_NAME)_chip   # or of the logo GDS

KLAYOUT ?= klayout

KLAYOUT_DIR     := $(realpath $(dir $(realpath $(lastword $(MAKEFILE_LIST)))))
TARGET_DIR      ?= $(realpath $(KLAYOUT_DIR)/..)
TOP_DESIGN      ?= iguana_chip
PROJ_NAME       ?= basilisk

GDS_DEF         ?= $(TARGET_DIR)/openroad/out/$(PROJ_NAME).final.def
GDS_OUT_DIR     ?= $(KLAYOUT_DIR)/out
GDS_OUT         := $(GDS_OUT_DIR)/$(PROJ_NAME).gds.gz
GDS_LOG         := $(GDS_OUT_DIR)/$(PROJ_NAME).stream.log

GDS_PDK_REF     := $(TARGET_DIR)/pdk/ihp-sg13g2/ihp-sg13g2/libs.ref
GDS_DLYLINE_DIR := $(TARGET_DIR)/src/mc_delay
GDS_SRAMS       := 64x64 256x48 256x64 512x64 1024x64 2048x64

# The LEFs the P&R flow reads (openroad/scripts/init_tech.tcl), so the DEF's
# cells resolve exactly as they did there - the delay line's .abst.lef included.
GDS_LEFS := \
	$(GDS_PDK_REF)/sg13g2_stdcell/lef/sg13g2_tech.lef \
	$(GDS_PDK_REF)/sg13g2_stdcell/lef/sg13g2_stdcell.lef \
	$(TARGET_DIR)/pdk/sg13g2_io/lef/sg13g2_io.lef \
	$(TARGET_DIR)/pdk/bondpad/lef/bondpad_70x70.lef \
	$(foreach s,$(GDS_SRAMS),$(GDS_PDK_REF)/sg13g2_sram/lef/RM_IHPSG13_1P_$(s)_c2_bm_bist.lef) \
	$(GDS_DLYLINE_DIR)/delay_line_D4_O1_6P000.abst.lef

# Every placeable cell's geometry. All SRAM sizes: one the DEF does not use
# costs about a second and is dropped as an unused top cell.
# Recursive (=): IO_GDS, the fetched IO library GDS, is defined further down.
GDS_GDS = \
	$(GDS_PDK_REF)/sg13g2_stdcell/gds/sg13g2_stdcell.gds \
	$(GDS_DLYLINE_DIR)/delay_line_D4_O1_6P000.gds \
	$(foreach s,$(GDS_SRAMS),$(GDS_PDK_REF)/sg13g2_sram/gds/RM_IHPSG13_1P_$(s)_c2_bm_bist.gds) \
	$(IO_GDS) \
	$(TARGET_DIR)/pdk/bondpad/gds/bondpad_70x70.gds

# Cells allowed to stream empty, by exact-name regex. Empty since the pad ring
# moved to sg13g2_io (change public-io-ring): every instantiated cell, IO cells
# and bondpads included, must have geometry. Kept, and logged, for debugging.
GDS_IO_ALLOW ?=

# IHP's KLayout tech (run_drc.py, rule decks, seal-ring PCell code), pinned
# apart from the PDK submodule (design D1). IHP-Open-PDK main, 2026-11-10.
IHP_KLAYOUT_REPO ?= https://github.com/IHP-GmbH/IHP-Open-PDK.git
IHP_KLAYOUT_REV  := e73adb4045731ddec21634146d536380057f6a26
IHP_KLAYOUT_ROOT ?= $(KLAYOUT_DIR)/klayout-tech
IHP_KLAYOUT      := $(IHP_KLAYOUT_ROOT)/ihp-sg13g2/libs.tech/klayout
# The pad ring's IO library comes from the same commit (change public-io-ring,
# design D3): its LEF/Liberty/Verilog are committed under pdk/sg13g2_io (the
# fetch checks them against the commit), its GDS is fetched with the tech.
IO_VIEWS_DIR     := $(TARGET_DIR)/pdk/sg13g2_io
IO_GDS           := $(IHP_KLAYOUT_ROOT)/ihp-sg13g2/libs.ref/sg13g2_io/gds/sg13g2_io.gds

# Seal ring around the DEF's die area plus SEAL_MARGIN um per side (croc's 42).
SEAL_MARGIN ?= 42
SEAL_RING   := $(GDS_OUT_DIR)/seal_ring.gds.gz
SEAL_OUT    := $(GDS_OUT_DIR)/$(PROJ_NAME).sealed.gds.gz
SEAL_LOG    := $(GDS_OUT_DIR)/$(PROJ_NAME).seal.log

# Minimal DRC (IHP run_drc.py --minimum_drc --no_density --no_feol) with the IP waiver
# list. Each job is a klayout process holding the whole layout: one job ran the
# full die in 69 min at a 29.5 GB peak on the lane VM (run 46195719904), and
# more jobs would load it once per rule table.
DRC_JOBS    ?= 1
DRC_DIR     := $(GDS_OUT_DIR)/drc-minimal
DRC_WAIVERS ?= $(KLAYOUT_DIR)/drc-waivers.yaml
# The GDS to check and its top cell: the sealed GDS by default, or the logo GDS
# (change chip-artwork, design D4): make drc DRC_GDS=$(LOGO_OUT) DRC_TOP=$(PROJ_NAME)_chip
DRC_GDS     ?= $(SEAL_OUT)
DRC_TOP     ?= $(TOP_DESIGN)_sealed

gds: drc-tech
	@test -f "$(GDS_DEF)" || { echo "ERROR: DEF not found: $(GDS_DEF) (set GDS_DEF=...)" >&2; exit 1; }
	mkdir -p $(GDS_OUT_DIR)
	rm -f $(GDS_OUT)
	$(KLAYOUT) -b \
		-rd in_def="$(GDS_DEF)" \
		-rd lef_files="$(strip $(GDS_LEFS))" \
		-rd gds_files="$(strip $(GDS_GDS))" \
		-rd layer_map="$(KLAYOUT_DIR)/src/sg13g2.map" \
		-rd design_name="$(TOP_DESIGN)" \
		-rd io_allow="$(GDS_IO_ALLOW)" \
		-rd out_file="$(GDS_OUT)" \
		-r $(KLAYOUT_DIR)/scripts/def2stream.py \
		> $(GDS_LOG) 2>&1; \
	rc=$$?; cat $(GDS_LOG); exit $$rc

gds-clean:
	rm -f $(GDS_OUT) $(GDS_LOG)

drc-tech:
	$(KLAYOUT_DIR)/scripts/fetch_klayout_tech.sh "$(IHP_KLAYOUT_ROOT)" "$(IHP_KLAYOUT_REPO)" "$(IHP_KLAYOUT_REV)" "$(IO_VIEWS_DIR)"

seal: drc-tech
	@test -f "$(GDS_OUT)" || { echo "ERROR: streamed GDS not found: $(GDS_OUT) (run make gds)" >&2; exit 1; }
	@test -f "$(GDS_DEF)" || { echo "ERROR: DEF not found: $(GDS_DEF) (set GDS_DEF=...)" >&2; exit 1; }
	rm -f $(SEAL_RING) $(SEAL_OUT)
	$(KLAYOUT_DIR)/scripts/seal.sh "$(strip $(KLAYOUT))" "$(IHP_KLAYOUT)" "$(GDS_DEF)" "$(GDS_OUT)" \
		"$(TOP_DESIGN)" "$(SEAL_MARGIN)" "$(SEAL_RING)" "$(SEAL_OUT)" > $(SEAL_LOG) 2>&1; \
	rc=$$?; grep -v 'Box.destroy: already destroyed' $(SEAL_LOG); exit $$rc

seal-clean:
	rm -f $(SEAL_RING) $(SEAL_OUT) $(SEAL_LOG)

drc: drc-tech
	@test -f "$(DRC_GDS)" || { echo "ERROR: GDS to check not found: $(DRC_GDS) (run make seal, or set DRC_GDS=...)" >&2; exit 1; }
	$(KLAYOUT_DIR)/scripts/drc.sh "$(IHP_KLAYOUT)" "$(DRC_GDS)" "$(DRC_TOP)" \
		"$(DRC_DIR)" "$(DRC_JOBS)" "$(DRC_WAIVERS)"

drc-clean:
	rm -rf $(DRC_DIR)

# Stage D, change fill-and-signoff-drc: IHP's Metal/TopMetal/Activ fill of the
# finished GDS, then the full DRC of the filled GDS in parts.
#
#   make fill [FILL_GDS=...] [FILL_WINDOW=500] [FILL_JOBS=8]  # out/$(PROJ_NAME).filled.gds.gz, logs in out/fill/
#   make drc-full [DRC_FULL_JOBS=3] [DRC_NET_TIMEOUT=8h] [DRC_FULL_PARTS="nwell main"]
#
# FILL_GDS defaults to the logo GDS when it exists, else the sealed GDS (the
# filler fills only inside the seal ring). DRC_FULL_GDS defaults to the filled
# GDS, DRC_FULL_TOP to its only top cell.
FILL_GDS        ?= $(if $(wildcard $(LOGO_OUT)),$(LOGO_OUT),$(SEAL_OUT))
FILL_OUT        := $(GDS_OUT_DIR)/$(PROJ_NAME).filled.gds.gz
FILL_DIR        := $(GDS_OUT_DIR)/fill
# Window size (um) and windows at a time of the Activ/GatPoly pass (change
# fill-and-signoff-drc D1: flat, it peaked at 124 GiB on the full die).
FILL_WINDOW     ?= 500
FILL_JOBS       ?= 8
DRC_FULL_GDS    ?= $(FILL_OUT)
DRC_FULL_TOP    ?=
DRC_FULL_DIR    := $(GDS_OUT_DIR)/drc-full
# Parts at a time: each holds the whole layout (the minimal run peaked at
# 29.5 GB), so 3 on the 128 GB lane VM.
DRC_FULL_JOBS   ?= 3
# Time limit for each net-based part (nwell, nbulay, antenna), timeout(1) syntax.
DRC_NET_TIMEOUT ?= 8h
DRC_FULL_PARTS  ?=

fill: drc-tech
	@test -f "$(FILL_GDS)" || { echo "ERROR: GDS to fill not found: $(FILL_GDS) (run make seal or make logo, or set FILL_GDS=...)" >&2; exit 1; }
	$(KLAYOUT_DIR)/scripts/fill.sh "$(strip $(KLAYOUT))" "$(IHP_KLAYOUT)" "$(FILL_GDS)" "$(FILL_OUT)" "$(FILL_DIR)" "$(FILL_WINDOW)" "$(FILL_JOBS)"

fill-clean:
	rm -rf $(FILL_OUT) $(FILL_DIR)

drc-full: drc-tech
	@test -f "$(DRC_FULL_GDS)" || { echo "ERROR: GDS to check not found: $(DRC_FULL_GDS) (run make fill, or set DRC_FULL_GDS=...)" >&2; exit 1; }
	$(KLAYOUT_DIR)/scripts/drc_full.sh "$(IHP_KLAYOUT)" "$(DRC_FULL_GDS)" "$(DRC_FULL_TOP)" \
		"$(DRC_FULL_DIR)" "$(DRC_FULL_JOBS)" "$(DRC_NET_TIMEOUT)" "$(DRC_WAIVERS)" $(DRC_FULL_PARTS)

drc-full-clean:
	rm -rf $(DRC_FULL_DIR)

.PHONY: gds gds-clean drc-tech seal seal-clean drc drc-clean fill fill-clean drc-full drc-full-clean

# Stage E: logo and die render (change chip-artwork). Uses the variables above.
include $(TARGET_DIR)/artistic/artistic.mk
