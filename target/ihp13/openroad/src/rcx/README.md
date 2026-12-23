# OpenRCX extraction rules for SG13G2

`IHP_rcx_patterns.rules` is the parasitic-extraction rules file that the `final`
stage's post-route timing report reads (`scripts/pnr/final.tcl`, change
`refocus-on-fabricable-chip` design D4).

| | |
|---|---|
| Source | [OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts) `flow/platforms/ihp-sg13g2/IHP_rcx_patterns.rules` |
| Commit | `7747f88f70daaeb63f43ce36e71829707b7e3fa7` (2023-12-16, "Update ihp-sg13g2 parasitics rules"), the last commit that touched the file |
| SHA-256 | `ffda02d57a6ecb39b02268be9511d89ef072911f17bd2dcd095f3f3cbeb5a905` |
| Layers | 7 (`LayerCount 7`): Metal1–Metal5, TopMetal1, TopMetal2 |
| Licence | ORFS licenses only its build and run scripts (BSD 3-Clause, `LICENSE_BUILD_RUN_SCRIPTS`). The `ihp-sg13g2` platform directory has no licence file of its own. The IHP Open PDK it is derived from is Apache-2.0. |

The file is copied unchanged. Before replacing it, check that the new file
still has `LayerCount 7` with the same layer order. Then compare one run's
extracted WNS with its `grt`-estimated WNS, and record the gap in
`docs/tapeout.md`.
