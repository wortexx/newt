# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Logo on top metal and die render with ArtistIC (docs/infra-plan.md Phase 19
# Stage E, change chip-artwork). Included from target/ihp13/klayout/klayout.mk,
# whose variables it uses - not from iguana.mk, which is a synth cache key input.
#
#   make artwork-tool        # fetch the pinned ArtistIC (once)
#   make logo                # out/$(PROJ_NAME).logo.gds.gz from the sealed GDS
#   make render              # out/render/: plain and annotated die render
#   make artwork             # logo, then render
#   make artwork-project     # only write newt.gen.toml (for bin/artistic inspect)
#
# The logo artwork is src/logo.svg, else src/logo.png, else the placeholder.

ARTISTIC_DIR  := $(TARGET_DIR)/artistic
ARTISTIC_REPO ?= https://github.com/pulp-platform/artistic.git
# Croc's pin (v0.1.0 + 18), 2026-10-13.
ARTISTIC_REV  := c744c4f0d0cd54966d218ca5a1bc3e6792a23fc1
ARTISTIC_ROOT ?= $(ARTISTIC_DIR)/artistic
ARTISTIC      := $(ARTISTIC_ROOT)/bin/artistic
ARTISTIC_TOML := $(ARTISTIC_DIR)/newt.toml
ARTISTIC_GEN  := $(ARTISTIC_DIR)/newt.gen.toml
ARTISTIC_WORK := $(ARTISTIC_DIR)/work

LOGO_SRC := $(firstword $(wildcard $(ARTISTIC_DIR)/src/logo.svg $(ARTISTIC_DIR)/src/logo.png) \
                        $(ARTISTIC_DIR)/src/logo_placeholder.svg)
LOGO_OUT := $(GDS_OUT_DIR)/$(PROJ_NAME).logo.gds.gz
LOGO_LOG := $(GDS_OUT_DIR)/$(PROJ_NAME).logo.log
RENDER_DIR := $(GDS_OUT_DIR)/render
RENDER_LOG := $(GDS_OUT_DIR)/$(PROJ_NAME).render.log

# Macro LEFs for the outline traces (the SRAMs and the delay line), as a TOML list.
# TOML allows the trailing comma.
comma := ,
ARTISTIC_LEFS := $(filter %_bist.lef %.abst.lef,$(GDS_LEFS))
ARTISTIC_LEF_LIST := [$(foreach f,$(ARTISTIC_LEFS),"$(f)"$(comma))]

# newt.gen.toml: newt.toml with this run's inputs. Kept beside newt.toml so its
# relative paths still hold. ArtistIC resolves the rest.
define artistic_gen
	sed -e 's|@SEALED_GDS@|$(SEAL_OUT)|' \
	    -e 's|@TECH_LYT@|$(IHP_KLAYOUT)/tech/sg13g2.lyt|' \
	    -e 's|@LOGO_SRC@|$(LOGO_SRC)|' \
	    -e 's|@LOGO_GDS@|$(LOGO_OUT)|' \
	    -e 's|@DEF@|$(GDS_DEF)|' \
	    -e 's|"@MACRO_LEFS@"|$(ARTISTIC_LEF_LIST)|' \
	    -e 's|"@SEAL_OFFSET@"|[$(SEAL_MARGIN), $(SEAL_MARGIN)]|' \
	    $(ARTISTIC_TOML) > $(ARTISTIC_GEN)
endef

# ArtistIC stamps the logo with `git rev-parse` in this directory: a container
# on a host checkout needs the repository marked safe.
ARTISTIC_ENV := GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory \
                GIT_CONFIG_VALUE_0="$(realpath $(TARGET_DIR)/../..)"

artwork-tool:
	$(ARTISTIC_DIR)/scripts/fetch_artistic.sh "$(ARTISTIC_ROOT)" "$(ARTISTIC_REPO)" "$(ARTISTIC_REV)"

# Only write newt.gen.toml, e.g. for `$(ARTISTIC) inspect $(ARTISTIC_GEN)`.
artwork-project:
	$(artistic_gen)

logo: drc-tech artwork-tool
	@test -f "$(SEAL_OUT)" || { echo "ERROR: sealed GDS not found: $(SEAL_OUT) (run make seal)" >&2; exit 1; }
	rm -f $(LOGO_OUT) $(LOGO_LOG) $(GDS_OUT_DIR)/$(PROJ_NAME).logo_merge.json \
		$(GDS_OUT_DIR)/$(PROJ_NAME).logo_geometry.svg
	$(artistic_gen)
	{ case "$(LOGO_SRC)" in \
		*/logo_placeholder.svg) echo "logo artwork: PLACEHOLDER $(LOGO_SRC) (check in src/logo.svg or src/logo.png)" ;; \
		*) echo "logo artwork: $(LOGO_SRC)" ;; esac; \
	  $(ARTISTIC_ENV) $(ARTISTIC) logo prepare $(ARTISTIC_GEN) && \
	  $(ARTISTIC_ENV) $(ARTISTIC) logo merge $(ARTISTIC_GEN) && \
	  cp $(ARTISTIC_WORK)/logo_merge.json $(GDS_OUT_DIR)/$(PROJ_NAME).logo_merge.json && \
	  cp $(ARTISTIC_WORK)/$(PROJ_NAME)_logo_geometry.svg $(GDS_OUT_DIR)/$(PROJ_NAME).logo_geometry.svg && \
	  cp $(ARTISTIC_WORK)/$(PROJ_NAME)_chip.gds.gz $(LOGO_OUT); \
	} > $(LOGO_LOG) 2>&1; \
	rc=$$?; grep -v 'Box.destroy: already destroyed' $(LOGO_LOG); exit $$rc

render: drc-tech artwork-tool
	@test -f "$(LOGO_OUT)" || { echo "ERROR: logo GDS not found: $(LOGO_OUT) (run make logo)" >&2; exit 1; }
	@test -f "$(GDS_DEF)" || { echo "ERROR: DEF not found: $(GDS_DEF) (set GDS_DEF=...)" >&2; exit 1; }
	rm -rf $(RENDER_DIR) $(RENDER_LOG)
	$(artistic_gen)
	{ $(ARTISTIC_ENV) $(ARTISTIC) render generate $(ARTISTIC_GEN) && \
	  $(ARTISTIC_ENV) $(ARTISTIC) render compose $(ARTISTIC_GEN) && \
	  $(ARTISTIC_ENV) $(ARTISTIC) render annotate $(ARTISTIC_GEN) && \
	  mkdir -p $(RENDER_DIR) && \
	  cp $(ARTISTIC_WORK)/$(PROJ_NAME)_render.png $(ARTISTIC_WORK)/$(PROJ_NAME)_render.jpg \
	     $(ARTISTIC_WORK)/$(PROJ_NAME)_render.pdf $(ARTISTIC_WORK)/$(PROJ_NAME)_modules.png \
	     $(ARTISTIC_WORK)/$(PROJ_NAME)_modules.jpg $(ARTISTIC_WORK)/$(PROJ_NAME)_modules.pdf \
	     $(RENDER_DIR)/; \
	} > $(RENDER_LOG) 2>&1; \
	rc=$$?; grep -v 'Box.destroy: already destroyed' $(RENDER_LOG); exit $$rc

artwork: logo render

artwork-clean:
	rm -rf $(ARTISTIC_WORK) $(ARTISTIC_GEN) $(LOGO_OUT) $(LOGO_LOG) $(RENDER_DIR) $(RENDER_LOG) \
		$(GDS_OUT_DIR)/$(PROJ_NAME).logo_merge.json $(GDS_OUT_DIR)/$(PROJ_NAME).logo_geometry.svg

.PHONY: artwork-tool artwork-project logo render artwork artwork-clean
