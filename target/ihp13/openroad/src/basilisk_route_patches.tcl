# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Post-route geometry patches that final.tcl applies through
# pnr_apply_route_patches (scripts/pnr/route_patch.tcl), before fillers,
# the final checkpoint and the DEF. Each one fixes a single router shape
# that detailed_route accepts but IHP's minimal DRC deck flags.
#
# Format: net name -> list of {old new} edits. An item is a wire segment
# `<layer> x1 y1 x2 y2` or a via `<bottom layer> x y <via>`, in DEF units
# (1000 per um), with explicit coordinates (no `*`). An empty `new` removes
# the item. A net is patched only when every `old` item matches exactly once;
# otherwise it is left as routed with a warning, and minimal DRC decides.
#
# The routing is deterministic for identical inputs, so these match only the
# routing they were taken from; any change upstream of drt (or a new drt
# result) makes them stale, which the warning shows.

set pnr_route_patches {}

# Run 48214832336 (public-io-ring 7.1), minimal DRC M2.b at (3569.6, 2810.5):
# a 5 nm jog between the Via1 pin access and the wire above it leaves a
# same-net Metal2 notch the router does not see. Straighten it at x 3569700.
dict set pnr_route_patches \
    {i_iguana_soc.i_cheshire_soc.gen_cva6_cores.__0.i_core_cva6/_079887_} {
    {{Metal2 3569700 2810395 3569700 2810430} {Metal2 3569700 2810395 3569700 2810640}}
    {{Metal2 3569705 2810430 3569705 2810640} {}}
    {{Metal2 3569700 2810430 3569705 2810430} {}}
    {{Metal2 3569705 2810640 3573120 2810640} {Metal2 3569700 2810640 3573120 2810640}}
}
