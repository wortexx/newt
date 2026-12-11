# Proposal

## Why

The chip's pad ring uses Basilisk's pre-release IHP IO cells (`ixc013_b16m*`, `ixc013_i16x`, `vddpad`/`gndpad`/`vddcore`/`gndcore`, `corner`, `filler*u`). These cells have a LEF and Liberty under `target/ihp13/pdk/future/sg13g2_iocell/`, but no public GDS and no public Verilog. As a result, the 148 pads stream empty, and Stages A, B and E have to allow for that: 12 cells and 1,962 instances in Stage A. The die is not a fabricable layout, and seal ring, DRC and render all work around a hole at the chip edge. IHP-Open-PDK now ships a public IO library, `sg13g2_io`: LEF, Liberty, Verilog, a GDS that the 2026-06 "I/O Update 2" made abutment-DRC-clean, and croc-proven use with a separate `bondpad_70x70`. This is Phase 19 Stage C in `docs/infra-plan.md`. It is the only stage that changes the chip, and Stage D (fill, full signoff DRC) depends on it.

## What Changes

- **Pad ring on the public library.** Each pad wrapper in `target/ihp13/src/mc_pad.sv` maps one-to-one onto an `sg13g2_io` cell:
  - `mc_pad_in` → `sg13g2_IOPadIn`
  - `mc_pad_io` → `sg13g2_IOPadInOut16mA`
  - core supply pads → `sg13g2_IOPadVdd`/`IOPadVss`
  - IO supply pads → `sg13g2_IOPadIOVdd`/`IOPadIOVss`
  - `corner` → `sg13g2_Corner`
  - fillers → `sg13g2_Filler*`

  The pad count (68 signal and 80 supply), order and instance names (`pad_*.i_pad`) stay the same, so the QFN88 pin map and every constraint keyed on instance names still apply. Each pad gets a `bondpad_70x70` outside the IO cell, placed by OpenROAD as in croc.
- **BREAKING: no on-chip pull resistors.** `sg13g2_io` has no pull-up or pull-down equivalent of `ixc013_b16mpup`/`ixc013_b16mpdn`. The 15 pads that had one (reset, boot mode, JTAG, UART, I2C, SPI chip selects, USB clock) become plain `sg13g2_IOPadInOut16mA`. The board has to supply those pulls. The pin table records which pins need them, and the simulation fixture models them as board components.
- **Geometry: the same core, a smaller die.** The new ring is 180 µm of IO cell plus a 70 µm bondpad, against 310 µm today. The core area, macro placement and power grid stay identical to run `45365266924`, the die shrinks by about 120 µm per axis (from 7,598 × 6,658 to about 7,478 × 6,538 µm), and each pad keeps its position relative to the core. PPA differences can therefore be traced to the pad ring.
- **Library source on one pin.** The small views (LEF, Liberty, Verilog) are committed under `target/ihp13/pdk/sg13g2_io/`, so they are synth cache-key inputs. They come from IHP-Open-PDK `e73adb40`, the commit Stage B already pins for the KLayout tech. The 71 MB IO GDS is fetched at that same commit, next to the KLayout tech, and a check fails if the committed views differ from the fetched commit. The bondpad LEF and GDS come from croc at a pinned commit (SHL-0.51). The pre-release `future/sg13g2_iocell/` library and the dead ICeWall `basilisk.strategy` that sources it are removed.
- **Flow follows the new cells:**
  - synthesis tech libs
  - OpenROAD `init_tech.tcl` (Liberty and LEF, corner, fillers, IO and corner sites, bondpad, dont-use list)
  - `basilisk_io.tcl` (sites, offsets, `place_bondpad`)
  - power-grid global connections (`vdd`/`vss`/`iovdd`/`iovss`)
  - SDC pin names (`PAD`/`DIN`/`DOUT`/`OEN` → `pad`/`c2p`/`p2c`/`c2p_en`; driving cell and load)
  - Bender simulation sources
- **The GDS has no empty cells.** `def2stream` gets the IO and bondpad GDS, and the IO allow-list is empty, so any empty instantiated cell fails the stream. Minimal DRC runs on the full pad ring. A pad-ring DRC item can only be waived per shipped IHP or croc cell, with evidence.
- **New P&R reference run.** Full synthesis plus P&R on the VM, and the chip-finishing lane (GDS, seal, minimal DRC, logo, render) on its DEF. PPA is compared against `45365266924`: die and core area, cell count, WNS/TNS, power, route DRC and antenna counts. The die render under `docs/figures/die/` is regenerated from the new run.

## Capabilities

### New Capabilities

- `pad-ring`: the chip's IO pad ring. It covers which library its cells come from and how that library is pinned, the pad map (types, count, order, names, pins that need board pulls), the ring geometry relative to the core and the bondpads, the supply connections, the simulation models, and timing constraints that keep matching the pad pins.

### Modified Capabilities

- `chip-finishing`:
  - The stream no longer allows empty IO cells; every instantiated cell, pads and bondpads included, carries geometry.
  - The pinned IHP-Open-PDK fetch also provides the IO library's GDS.
  - The minimal-DRC and die-render scenarios move to the new reference run, and pad-ring items can be waived only per shipped cell.

## Impact

- **Flow stages:** RTL (`mc_pad.sv`, `iguana_chip.sv` pad wrappers), sim (Bender sources, fixture board pulls; Questa, Verilator and Xcelium), synth (IO Liberty; full re-synthesis, since `target/ihp13/pdk`, `target/ihp13/src` and `hw` are synth cache-key inputs), backend (floorplan, pad ring, PDN connections, SDC), chip finishing (`klayout.mk`, IO GDS fetch, DRC waivers), CI (`pnr.yml` fetch ordering; one full synth + P&R reference run), docs. No software change.
- **Code:**
  - `target/ihp13/src/mc_pad.sv`, `hw/iguana_chip.sv`
  - `target/ihp13/pdk/sg13g2_io/` (new), `target/ihp13/pdk/bondpad/` (new), `target/ihp13/pdk/future/sg13g2_iocell/` (removed)
  - `target/ihp13/yosys/technology.mk`
  - `target/ihp13/openroad/scripts/{init_tech,floorplan_ring_2way,floorplan_ring_4way,power_grid_stripes,power_grid,chip}.tcl`
  - `target/ihp13/openroad/src/{basilisk_io.tcl,basilisk.sdc,basilisk_postcts.sdc}`, `target/ihp13/openroad/src/basilisk.strategy` (removed)
  - `target/ihp13/klayout/{klayout.mk,drc-waivers.yaml}`, `target/ihp13/klayout/scripts/fetch_klayout_tech.sh`
  - `Bender.yml`, `target/verilator/verilator.mk`, `target/sim/src/fixture_iguana.sv`, `target/xcelium/` bundle file list
  - `docs/pnr-pipeline.md`, `docs/infra-plan.md` (Stage C), `AGENTS.md` if a command changes
- **Cost:** one full synthesis (about 3 h) and one P&R run (about 12–24 h) on the VM, plus the finishing lane (about 2.5 h). Any P&R checkpoint from before this change cannot be resumed afterwards.
- **Compatibility:** DEFs from earlier runs, which use the pre-release cells, can no longer be streamed at this commit. Their GDS, DRC and render results stay on record from Stages A, B and E, and an earlier commit still streams them.
- **Risks:**
  - The `sg13g2_io` cells may bring new minimal-DRC items.
  - The fast Liberty corner is `1p32V_3p6V_m40C`, not the pre-release library's `3p3V`.
  - Pad timing arcs differ, so Hyperbus IO timing moves.
