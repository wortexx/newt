# pad-ring Specification

## Purpose
Defines the chip's IO pad ring: which public IHP cells it is built from and how they are pinned, the pad map and pin obligations on the board, the ring's geometry around an unchanged core, its supply connections, and the models and constraints the rest of the flow uses for it.

## Requirements

### Requirement: Pad ring built only from public cells

Every IO cell, supply pad, corner, filler and bondpad in the chip SHALL come from a library with public LEF, Liberty, Verilog and GDS views. The IO cells SHALL come from IHP's `sg13g2_io` at one pinned IHP-Open-PDK commit. The bondpad SHALL come from a pinned external source whose licence is recorded. No cell of the pre-release IO library SHALL remain in the RTL, the netlist, the floorplan or the DEF.

#### Scenario: No pre-release cell left

- **WHEN** the synthesized netlist and the routed DEF of the reference run are searched for `ixc013_*`, `vddpad`, `gndpad`, `vddcore`, `gndcore`, `corner`, `filler*u` and `power_cut*`
- **THEN** none is found, and every pad-ring instance is an `sg13g2_io` cell or the bondpad

#### Scenario: Views and GDS from the same commit

- **GIVEN** the committed `sg13g2_io` LEF, Liberty and Verilog views and the IO GDS fetched at the pinned commit
- **WHEN** the view check runs
- **THEN** every committed view is identical to the file at the pinned commit, and the check exits 0

#### Scenario: A committed view drifts

- **GIVEN** a committed `sg13g2_io` view that differs from the file at the pinned commit
- **WHEN** the view check runs
- **THEN** it exits non-zero and names the file

### Requirement: Pad map keeps the chip's pins

The pad ring SHALL keep the existing pads: 68 signal pads and 80 supply pads, in the same order on each edge, with the same instance names and the same QFN88 pin numbers. Each pad SHALL keep its function and its pad-wrapper kind. Every input-only wrapper pad SHALL use the input cell. Every bidirectional wrapper pad, with or without a former pull resistor, SHALL use the 16 mA bidirectional cell. Core and IO supply pads SHALL use the matching core and IO supply cells.

#### Scenario: Same pads, new cells

- **WHEN** the reference run's floorplan is compared with run `45365266924`'s
- **THEN** both have the same pad instance names in the same order on each edge, every `mc_pad_in` pad is an `sg13g2_IOPadIn`, and every other signal pad is an `sg13g2_IOPadInOut16mA`
- **AND** the pads are 24 `sg13g2_IOPadVdd`, 24 `sg13g2_IOPadVss`, 16 `sg13g2_IOPadIOVdd` and 16 `sg13g2_IOPadIOVss`

### Requirement: Pins that need a board pull are documented

The chip SHALL have no on-chip pull resistors. The project documentation SHALL list every pin that needs an external pull-up or pull-down, with its direction, as a board requirement. That covers every pin whose pad had a pull resistor before this change. The simulation testbench SHALL model those pulls as board components.

#### Scenario: Pull list complete

- **WHEN** the documented pull list is compared with the pads that used a pull-up or pull-down cell before this change
- **THEN** it names all 15 of them with the same pull direction: pull-up on `rst_n`, `jtag_trst_n`, `uart_tx`, `uart_rx`, `i2c_sda`, `i2c_scl`, `spih_csb_0`, `spih_csb_1`, and pull-down on `boot_mode_0`, `boot_mode_1`, `jtag_tck`, `jtag_tms`, `jtag_tdi`, `jtag_tdo`, `usb_clk`

#### Scenario: Undriven input in simulation

- **GIVEN** the SoC simulation fixture leaves a pulled pin undriven
- **WHEN** the simulation runs
- **THEN** the pin settles at its documented pull level, not `X` or `Z`

### Requirement: Same core, ring sized to the cells

The floorplan SHALL keep the core area, macro placement and power grid relative to the core identical to run `45365266924` at the same die scale. The die SHALL be the core plus, on each side, the IO cell depth, the bondpad size and the power-ring space. Each pad SHALL keep its position relative to the core. Each bondpad SHALL lie outside its IO cell, centred on it, inside the die.

#### Scenario: Die from the core

- **WHEN** the floorplan runs at the default die scale
- **THEN** the core area has the same width and height as in run `45365266924`, the die is 120 µm smaller on each axis (each side's margin goes from 380 to 320 µm), and the log reports both areas

#### Scenario: Macros unchanged relative to the core

- **WHEN** the reference run's macro positions are compared with run `45365266924`'s, each measured from the core origin
- **THEN** every macro has the same offset and orientation

#### Scenario: Bondpads at the die edge

- **WHEN** the reference run's DEF is read
- **THEN** every signal and supply pad has exactly one bondpad, outside the IO cell toward the die edge and within the die area, and every top-level IO terminal lies on its bondpad

### Requirement: Supply pads connect to the rings

The core supply pads SHALL connect to the core power ring, and every pad's IO and core supply pins SHALL connect to the matching supply net through the IO cells' abutted rings. The floorplan's supply-grid check SHALL report no unconnected supply pad or pad-ring segment.

#### Scenario: Every supply pad on its net

- **WHEN** the floorplan stage finishes
- **THEN** each `sg13g2_IOPadVdd`/`IOPadVss` is on `VDD`/`VSS` and connected to the core ring, each `sg13g2_IOPadIOVdd`/`IOPadIOVss` is on `VDDIO`/`VSSIO`, and the supply-grid check reports zero unconnected shapes on any of these nets

### Requirement: Simulation uses the library's model

RTL, sv2v and netlist simulation SHALL model the pads with the `sg13g2_io` Verilog views committed with the library, not with a hand-written behavioural model. The SoC simulations that pass before this change SHALL still pass.

#### Scenario: SoC test still passes

- **WHEN** the SoC simulation runs `helloworld.spm` on the new pad ring
- **THEN** it prints `Hello World!` and exits 0, as before

### Requirement: Timing constraints match the new pad pins

Every timing constraint or exception that names a pad pin SHALL name it with the `sg13g2_io` pin names. Each such constraint SHALL match the same number of pads as it did on the pre-release cells. A constraint that matches nothing SHALL fail the stage that loads it, not pass silently.

#### Scenario: Hyperbus constraints still bind

- **WHEN** the constraints are loaded on the reference netlist
- **THEN** the Hyperbus RWDS input clock is defined on `pad_hyper_rwds.i_pad/pad`, the DQ and RWDS output constraints cover 9 `c2p` and 9 `c2p_en` pins, and the log reports these counts

#### Scenario: A stale pin name

- **GIVEN** a constraint that still names a pre-release pin such as `DIN`
- **WHEN** the constraints are loaded
- **THEN** the stage fails and names the constraint that matched nothing

### Requirement: New P&R reference with a PPA comparison

The change SHALL produce a new P&R reference run of the full flow on the new pad ring, including the finishing steps. It SHALL record that run's PPA next to run `45365266924`'s:

- die and core area
- cell count and area
- WNS and TNS per corner
- power
- detailed-route and antenna violation counts

Every difference SHALL be explained by the pad ring or named as unexplained.

#### Scenario: Comparison on record

- **WHEN** the change is complete
- **THEN** `docs/infra-plan.md` Phase 19 Stage C names the reference run, holds a table of these metrics for both runs, and explains each difference or marks it unexplained
