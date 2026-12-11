# Design

## Context

See proposal.md for the motivation. The current state that shapes the approach:

- **Pad cells.** `target/ihp13/src/mc_pad.sv` wraps the pre-release cells in eight modules: `mc_pad_in`, `mc_pad_io`, `mc_pad_io_pu`, `mc_pad_io_pd`, and the four supply pads. `hw/iguana_chip.sv` instantiates 148 of them as `pad_<name>`, each with an inner instance `i_pad`. The bidirectional cell's output enable is active-low, so the wrapper drives `.OEN(~oe_i)`.
- **Floorplan.** `floorplan_ring_{2,4}way.tcl` derive the die from the taped-out Basilisk die (6,230 × 5,478 µm) scaled by `pnr_die_scale`. The core margin is `padMargin` 310 plus `floorMargin` 70. `src/basilisk_io.tcl` then places each pad at an absolute die coordinate on a 1 µm `IOSite`, places `corner` and the `filler*u` cells, runs `connect_by_abutment`, and calls `place_io_terminals *.i_pad/PAD`. At the scale run `45365266924` used, the die is 7,598 × 6,658 µm.
- **Supply grid.** `power_grid{,_stripes}.tcl` connect `VDDCORE`/`VSSCORE`/`VDDPAD`/`VSSPAD` globally. The core ring is TopMetal1/TopMetal2 with `-connect_to_pads -connect_to_pad_layers TopMetal2`, the same as croc's.
- **Constraints.** `basilisk.sdc` and `basilisk_postcts.sdc` name pad pins directly: `pad_hyper_rwds.i_pad/PAD` is a clock source, the Hyperbus output constraints use `DIN`/`OEN`, and there are mux-to-pad false paths and `*/PAD` don't-touch nets. They also take the driving cell and load from `ixc013_*`.
- **Where the old cells are referenced.**
  - Synthesis reads the IO Liberty as a macro library (`yosys/technology.mk`).
  - Simulation reads `future/sg13g2_iocell/sg13g2_iocell.behav.sv` through `Bender.yml` and `verilator.mk`.
  - Chip finishing allow-lists the 15 pre-release cells as empty (`klayout.mk` `GDS_IO_ALLOW`).
- **Synth cache key.** The key covers `hw`, `target/ihp13/{pdk,src,yosys,pickle}`, `Bender.*` and the Makefiles. Anything committed there invalidates the cached netlist, so a change there forces a re-synthesis.
- **The new library.** At IHP-Open-PDK `e73adb40`, Stage B's KLayout-tech pin, `sg13g2_io` has:
  - IO cells 80 × 180 µm on `sg13g2_ioSite`, a 1 × 180 µm site
  - a corner 180 × 180 µm on `sg13g2_cornerSite`
  - fillers 1, 2, 5, 10, 20 and 50 µm wide
  - pins `pad`, `c2p`, `c2p_en` (active-high), `p2c`, `vdd`, `vss`, `iovdd`, `iovss`
  - no pull resistors and no bondpad
  - Liberty corners `typ_1p2V_3p3V_25C` and `fast_1p32V_3p6V_m40C`, among others
  - a Verilog model with `specify` blocks, and a 71 MB GDS

  Croc used the same library from 2024 until 2026-10 (croc `c92505a9`), with its own `bondpad_70x70` and `place_bondpad -offset {5.0 -70.0}`.

## Goals / Non-Goals

**Goals:**

- A pad ring where every cell has public geometry, so the GDS is a complete die.
- The smallest change that achieves it, so the PPA difference from `45365266924` comes from the pads.
- One IHP-Open-PDK pin for everything taken from IHP outside the PDK submodule: KLayout tech, IO views and IO GDS.

**Non-Goals:**

- Moving the PDK submodule (`4fdc719`). Standard-cell and SRAM views stay as they are.
- Changing the package, the pin map, or the number of supply pads (no ESD or IR re-analysis).
- Choosing cells per direction, croc-style (`IOPadOut*` for outputs, `IOPadIn` for every input). That is a later, separate change.
- Fill, full DRC, antenna signoff and LVS. Those are Stage D.
- Keeping DEFs from earlier runs streamable at this commit.

## Decisions

### D1 — One-to-one cell map by wrapper

Each wrapper keeps its module name and ports. Only its inner cell changes:

| Wrapper | Old cell | New cell | Pin mapping |
| --- | --- | --- | --- |
| `mc_pad_in` | `ixc013_i16x` | `sg13g2_IOPadIn` | `PAD`→`pad`, `DOUT`→`p2c` |
| `mc_pad_io` | `ixc013_b16m` | `sg13g2_IOPadInOut16mA` | `DIN`→`c2p`, `DOUT`→`p2c`, `OEN(~oe_i)`→`c2p_en(oe_i)` |
| `mc_pad_vddco` / `mc_pad_gndco` | `vddcore` / `gndcore` | `sg13g2_IOPadVdd` / `sg13g2_IOPadVss` | — |
| `mc_pad_vddio` / `mc_pad_gndio` | `vddpad` / `gndpad` | `sg13g2_IOPadIOVdd` / `sg13g2_IOPadIOVss` | — |

`mc_pad_io_pu` and `mc_pad_io_pd` are deleted. Their 15 instances in `iguana_chip.sv` become `mc_pad_io`, each with a comment naming the board pull it needs. Instance names stay `pad_<name>.i_pad`. Those names are what `basilisk_io.tcl`, the SDC and the QFN88 comments use.

- *Why not keep `_pu`/`_pd` as aliases?* A module named "pull-up" that has no pull-up misleads.
- *Why not use `IOPadIn` for the input-only `_pd`/`_pu` pads* (boot mode, JTAG inputs, `uart_rx`, `rst_n`, `usb_clk`)? It would also be correct and is what croc does. But it changes more cells than the one-to-one swap, which mixes two effects in the comparison. Recorded as a follow-up.

The output-enable inverter disappears from the netlist, because `c2p_en` is active-high. That counts as a pad-ring difference in the PPA table.

### D2 — Same core, smaller die

The user's decision. The floorplans stop treating the die as the input. The invariant is the core: `coreW = (6230 − 2·380)·scale` (likewise for H), which is exactly the core of every earlier run at that scale. The die is derived from it:

```
die = core + 2 · (padD 180 + padBond 70 + floorMargin 70) = core + 2 · 320
```

The old margin 380 becomes a named constant, `legacyCoreMargin`, with a comment saying it exists only to reproduce the earlier core. The 1 µm whole-micron rounding is kept.

Every macro, stripe and ring offset in the flow is already relative to the core, so the core content is the earlier layout shifted by −60 µm on both axes. `basilisk_io.tcl` locations are rewritten relative to the core edge: `location = coreOffset + (old − 380)`. Each pad therefore sits where it did relative to the core. On every edge the first pad clears the corner: the corner spans 70–250 µm from the die edge, and the first pad starts at 310 µm or more. The pitch stays 130 µm (west and east) and 138 µm (north and south). With 80 µm cells, each gap of 50–58 µm takes `sg13g2_Filler*`. Bondpads at the same pitch are 60–68 µm apart, above croc's 90 µm minimum pitch.

**Alternative: keep the die, so the core grows.** Rejected by the user. Utilization and placement would shift, which confounds the comparison.

### D3 — IO views committed, GDS fetched, one pin

The LEF, the two Liberty corners the flow reads, and the Verilog are copied byte-for-byte from `e73adb40` into `target/ihp13/pdk/sg13g2_io/{lef,lib,verilog}/`. A `README.md` beside them records the source commit, the path and the Apache-2.0 notice. They sit inside the synth cache key, so a later bump re-synthesizes. They are about 0.5 MB.

`fetch_klayout_tech.sh` adds `/ihp-sg13g2/libs.ref/sg13g2_io/` to its sparse set, at the same pin and under the same stamp. Blobless and sparse, that adds about 72 MB once per workspace. After checkout, the script runs `cmp` between each committed view and its fetched counterpart and fails naming any file that differs (spec `pad-ring`, "Views and GDS from the same commit"). `make gds` gains the fetch as a prerequisite, because the stream now needs the IO GDS.

Alternatives:

- **Move the PDK submodule to `e73adb40`.** That also moves the standard-cell, SRAM and tech-LEF views, so it re-synthesizes everything for reasons that have nothing to do with the pads. It confounds the comparison, and it is the kind of bump AGENTS.md wants measured separately.
- **Fetch the views at build time instead of committing them.** The synth cache key would miss them, and the fast-lane simulation would need network access to a 70 MB-class checkout.
- **Commit the GDS too.** 71 MB in git, for a file only the finishing lane reads.

Liberty corners: `tt` is `typ_1p2V_3p3V_25C`, and `ff` is `fast_1p32V_3p6V_m40C`. The library has no 3.3 V fast corner. Croc made the same choice.

### D4 — Croc's bondpad, placed by OpenROAD

Croc's `bondpad_70x70.lef`/`.gds` from `pulp-platform/croc@c92505a9` (`ihp13/pdk/{lef,gds}/`) is copied to `target/ihp13/pdk/bondpad/`. It is SHL-0.51, the hardware licence of this repo. Its README records where it came from. `basilisk_io.tcl` follows croc:

```
make_io_sites -horizontal_site sg13g2_ioSite -vertical_site sg13g2_ioSite \
              -corner_site sg13g2_cornerSite -offset 70 ...
place_bondpad -bond bondpad_70x70 -offset {5.0 -70.0} pad_*
```

It then runs `remove_io_rows`. `place_io_terminals` is dropped, because `place_bondpad` puts the IO terminals on the bondpads. The bondpad is a physical-only cell: it is not in the netlist and needs no Verilog.

**Alternative: generate a bondpad from IHP's KLayout `bondpad` PCell.** It has no LEF and has never been through an OpenROAD flow. Croc's has, including croc's tapeouts.

### D5 — Supply connections

The global connections become `vdd`→`VDD`, `vss`→`VSS`, `iovdd`→`VDDIO` and `iovss`→`VSSIO`, with croc's `*_RING` patterns for the abutment pins. The `VDDCORE`/`VSSCORE`/`VDDPAD`/`VSSPAD` lines go. The core ring keeps `-connect_to_pads -connect_to_pad_layers TopMetal2`. The `sg13g2_io` supply pins include TopMetal2 shapes on the core side.

**Revised during implementation (stub pad-ring runs, 2026-12-01).** The supply pads' pins are put on the chip nets with `global_connect` in `basilisk_io.tcl`, *before* `connect_by_abutment`, as croc does. Afterwards, abutment builds nets of its own (`IO_CORNER_NORTH_WEST_INST.vdd_RING` and so on), `global_connect` does not move pins already on a net, and `-connect_to_pads` finds no VDD/VSS pad pins.

That was already true of the pre-release ring. The DEF of run `45365266924` has `IO_CORNER_NORTH_WEST_INST.VDDCORE_RING`/`VDDPAD_RING`/… as separate special nets, so its core ring was never strapped to its pads. Nobody noticed because those pads had no geometry.

`sg13g2_io` carries core power on two rails, `vdd` and `vss`, that run through every pad, corner and filler. The core supply pads feed those rails; they are not end points the ring must reach one by one. So "48 of 48 pads reached" was the wrong check. `scripts/pdn_pad_connections.tcl` (`pdn_check_core_pads`, run right after `pdngen`) instead checks three things and fails the floorplan stage on any of them:

- every core supply pad's `vdd`/`vss` pins are on `VDD`/`VSS`;
- every pad-ring cell's `iovdd`/`iovss` pins are on `VDDIO`/`VSSIO`;
- each of `VDD` and `VSS` has straps from the core ring into the pad ring.

It logs the straps per die edge. On the stub ring, `pdngen` straps only the north and south edges: VDD 105 + 105, VSS 110 + 111. The west and east edges get none, with `-connect_to_pad_layers TopMetal2` or `{TopMetal1 TopMetal2}`, and with croc's narrower ring. Along the rails alone (about 0.735 mΩ/µm, roughly 4 Ω round trip from a mid-edge pad), the west/east pads would carry little of the chip's ≈870 mA. The 24 north/south pads would then carry about 70 mA each instead of about 36 mA.

**Decision (2026-12-01): explicit west/east straps.** `pdn_strap_side_pads` runs right after `pdngen`, before the check, and draws one strap per west/east core supply pad, where the current enters the rails:

- **`sg13g2_IOPadVdd`:** a TopMetal2 strap from the cell's TopMetal2 `vdd` pin (141.5–156.5 µm from the outer edge; only `IOPadVdd` has `vdd` on TopMetal2) to the outer VDD ring segment. It is 60 µm wide, on one layer, with no via.
- **`sg13g2_IOPadVss`:** a TopMetal1 strap from the cell's `vss` rail (160–178 µm) under the VDD ring to the inner VSS ring segment. Under the VDD ring, `pdngen` leaves 1.9 µm TopMetal1 via pads every 7.56 µm (the Metal1-rail via stacks), so the strap is cut into strips between them, with 1.64 µm spacing: 10 strips of about 2.4 µm per pad. Each strip reaches the TopMetal2 ring through `pdngen`'s own VSS via stacks under the VSS ring. Where a strip has none, the script adds `TopVia2EWNS` cuts, keeping clear of existing cuts. A first version put a full via array on top of those stacks, and minimal DRC flagged the merged cuts (`TV2.a` 3,120 and `TV2.b` 1,440 items). On the stub, all 120 strips connect through existing stacks, with no new cuts.

Nothing else sits on those layers on the strap paths inside the `sg13g2_io` cells (checked on their GDS). The script also checks every strap against other nets' special wiring on its layer and fails the stage on an overlap; that check is what found the via pads. On the stub ring the straps are VDD 6 + 6 and VSS 60 + 60 strips on the west/east edges, beside `pdngen`'s north/south ones.

**Revised after the first real floorplan (run `46724299360`, 2026-12-02): no `-connect_to_pads`; explicit north/south straps.** On the real netlist the floorplan stage failed after `pdngen`. With `-connect_to_pads`, `pdngen` trims the core grid's TopMetal2 stripes back into the core instead of extending them to the ring: 45 of 46 VDD stripes ended at y 324.13 µm, 2.8 µm inside the core, where run `45365266924`'s ran into the ring. That made them shorter than the core, so the channel-repair removal (`pdn_repair_straps.tcl`, which takes every vertical TopMetal2 strap shorter than the core) removed them too, together with the 431 north/south pad straps: 524 straps and 401,407 shapes, instead of 10 and 1,404. The after-check then found 782 unconnected VDD shapes, the east-edge SRAMs among them. The stub never showed it, because its runs kept the repair straps. Without `-connect_to_pads`, the same stub has all 49 + 49 stripes reaching the ring.

So the ring drops `-connect_to_pads`, and `pdn_strap_ns_pads` draws the north/south straps the way `pdngen` drew them, from the rails rather than from the supply pads. It draws one TopMetal2 strap per net in every 80 µm north/south pad cell:

- VDD over 3–36 µm of the cell, from the `vdd` rail (140–158 µm) to the outer VDD ring. On `sg13g2_IOPadVdd` it starts on that cell's TopMetal2 `vdd` pin instead.
- VSS over 41–77 µm, from 162 µm on the `vss` rail (160–178 µm), across the VDD ring to the inner VSS ring.

Each strap has a `TopVia2EWNS` array at both ends. It is split around other nets' TopMetal2 with 5 µm spacing: the core stripes that now run into the ring. TopMetal2 is free above 132.5 µm in every pad cell (`IOPadVdd`: above 156.5 µm), going by the LEF's pin and OBS shapes. The repair-strap rule also now ignores straps outside the core's y-range, so pad straps can never be taken for repairs again.

### D6 — Constraints follow the pins and must match

The pin renames in `basilisk.sdc`, `basilisk_postcts.sdc` and `chip.tcl` are mechanical: `PAD`→`pad`, `DIN`→`c2p`, `DOUT`→`p2c`, `OEN`→`c2p_en`. OpenSTA only warns when a `get_pins` pattern matches nothing, and AGENTS.md calls out that silent non-matches go unnoticed in this flow. So every pad-pin selection goes through a small helper, `expect_objs <n> <collection> <label>`, that errors when the count differs. The expected counts are taken from the current constraints on the pre-release netlist before the edit: for example 9 `c2p` and 9 `c2p_en` Hyperbus outputs, 1 `c2p` for `pad_hyper_ck`, and 1 RWDS clock pin.

The driving cell becomes `sg13g2_IOPadInOut16mA -pin pad`. The output load keeps its model (12 receiving pads plus a 7 pF trace) with the new input pad capacitance, 0.2345 pF typical: 9.8 pF instead of 20.3 pF. That difference is one the PPA table has to explain. The separate Hyperbus and serial-link `set_load` values do not change.

### D7 — Simulation

`Bender.yml`'s `ihp13` target lists `target/ihp13/pdk/sg13g2_io/verilog/sg13g2_io.v` instead of the behavioural file, and so does `verilator.mk`. Verilator ignores `specify` blocks; if it warns, the flow adds a `lint_off SPECIFYIGNORE` for that file only.

`fixture_iguana.sv` models the board: one `pullup`/`pulldown` per pin in the pull list. The Cheshire VIP's own pull-ups on I2C and SPI stay; duplicate pulls of the same direction are harmless. The Xcelium bundle takes its file list from Bender, and its build is re-run to confirm that.

### D8 — Remove, don't keep, the old library

`target/ihp13/pdk/future/sg13g2_iocell/` and `target/ihp13/openroad/src/basilisk.strategy` are deleted. The strategy file is an unused ICeWall pad-ring description that sources the old library's Tcl. `GDS_IO_ALLOW` becomes empty. The allow-list mechanism stays, logged as empty, for debugging.

**Alternative: keep both libraries behind a switch, so earlier DEFs still stream.** It doubles every pad-dependent file for a capability nobody needs: Stages A, B and E results are on record, and an earlier commit still streams those DEFs.

### D9 — Finishing on the new die

- `klayout.mk`: the LEF list gets the IO and bondpad LEFs, and the GDS list gets the fetched IO GDS and the bondpad GDS.
- The seal margin (42 µm) is unchanged. The ring follows the DEF's die area, so it shrinks with the die.
- The logo stays centred (`offset 0`), and its 4,200 µm box still fits the core.
- The render resolution is recomputed for the new die's aspect ratio: 4096 × 3587 for 7,562 × 6,622 µm sealed.

DRC waivers for pad-ring items are added only per shipped cell (spec `chip-finishing`), each with its rule, count and evidence. An item at an abutment or between the ring and top-level geometry is not waivable. If one appears, the fix goes into filler choice or placement.

### D10 — Reference run

The flow runs on the PR branch:

1. Synth lane, for the netlist and metrics.
2. `pnr.yml` full run, then the finishing steps on its DEF.
3. After merge, the same on `main` gives the reference run, the way Stages A and B recorded theirs.

The PPA table (spec `pad-ring`) is built from both runs' reports. Die and core area come from the floorplan log; cells and area from the synth and P&R reports; WNS, TNS and power per corner; route DRC and antenna counts. Every row with a difference gets a cause: the pad Liberty, the removed inverters, the smaller output load, the die area, or "unexplained".

`synth-baseline.json` is not reseeded. It is the Yosys adoption gate's reference, and this is not a Yosys change. The synth delta is recorded in the Stage C notes instead, as Phase 15 did for the Cheshire fork.

## Risks / Trade-offs

- **The `sg13g2_io` LEF may not load against the PDK submodule's older `sg13g2_tech.lef`**, for example because of an unknown via or a site or layer property. → The first implementation step loads `init_tech.tcl` alone in OpenROAD (seconds, no netlist). If it fails, add only the missing tech definitions from the same `e73adb40` tech LEF as a supplementary LEF, recorded in the README, rather than moving the submodule.
- **New minimal-DRC items in the IO cells.** The 2026-06 "I/O Update 2" lists abutment fixes, but `e73adb40`'s deck may still flag the cells. → Waive per shipped cell with evidence (D9). Abutment items count as real.
- **Pull resistors are gone.** A board built without them would see floating reset and boot-mode inputs. → The documented pull list (spec `pad-ring`), comments at each instance, and simulation pulls in the fixture. Accepted: there is no public cell with a pull.
- **Hyperbus IO timing moves**, through new pad arcs and the removed OEN inverter. The flow does not close timing today (WNS about −2.5 ns). → Report the Hyperbus groups separately in the comparison. No timing closure is promised.
- **Fast-corner IO voltage is 3.6 V instead of 3.3 V.** It only affects `ff` pad arcs. → Noted in the comparison.
- **Cost and old checkpoints.** One full synth plus P&R (about 15–27 h of VM time), and no earlier checkpoint can be resumed. → One reference run, plus a cheap staged check first: synth, then floorplan only, via the lane's stage inputs. Floorplan and pad-ring errors therefore show up within about 3.5 h rather than at the end.
- **The extra 72 MB fetch** for every workspace that streams GDS. → Done once per workspace, stamped, like the KLayout tech.

## Migration Plan

1. Land the change on a branch, then run synth, a floorplan-only check, and the full P&R plus finishing on that branch.
2. Merge, then run the reference run on `main` and record it in `docs/infra-plan.md` Stage C. Replace `docs/figures/die/` with its render.
3. Rollback is a revert. It restores the pre-release ring and re-synthesizes, since the cache key moves back. Checkpoints made after the change cannot be resumed on the reverted tree, and the reverse is also true.

## Open Questions

- Pure-input and pure-output pads could move to `IOPadIn`/`IOPadOut*` (croc-style), and some bidirectional pads to `IOPadInOut4mA` or `IOPadInOut30mA`. That is a follow-up once the one-to-one ring is measured, and it does not change this change's specs or tasks.
