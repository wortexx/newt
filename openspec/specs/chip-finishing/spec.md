# chip-finishing Specification

## Purpose
Turns the routed design that place and route produces into layout data, a GDS with the geometry of every cell, so the die can be viewed, checked by DRC and extended with seal ring and artwork.

## Requirements

### Requirement: Stream the routed DEF to GDS

The flow SHALL provide one command that converts a routed DEF into a gzip-compressed GDS of the whole chip, with top cell `iguana_chip`, and writes a log of the conversion. Without arguments it SHALL read the flow's own `basilisk.final.def`. It SHALL also accept any other DEF path, so a DEF from a CI run can be streamed locally.

#### Scenario: Stream the flow's own DEF

- **GIVEN** `target/ihp13/openroad/out/basilisk.final.def` exists
- **WHEN** the GDS command runs without arguments
- **THEN** it writes `basilisk.gds.gz` with top cell `iguana_chip` and a stream log, and exits 0

#### Scenario: Stream a DEF from elsewhere

- **WHEN** the GDS command runs with the path of a DEF downloaded from a P&R lane run
- **THEN** it streams that DEF instead of the flow's own

#### Scenario: No DEF

- **WHEN** the GDS command runs and the DEF it was given does not exist
- **THEN** it exits non-zero with an error naming the missing path, and writes no GDS

### Requirement: Cells carry their own geometry

Every cell the DEF instantiates SHALL appear in the GDS with the geometry from its library or macro GDS. That covers the standard cells, every SRAM size the floorplan can place, the Hyperbus delay line, the `sg13g2_io` pad, corner and filler cells, and the bondpad. Routing, special routing (the power grid) and vias SHALL come from the DEF.

#### Scenario: Standard cells, SRAMs and delay line are filled

- **WHEN** the reference run's DEF is streamed
- **THEN** no instance of a standard cell, an `RM_IHPSG13_1P_*` SRAM or `delay_line_D4_O1_6P000` refers to an empty cell

#### Scenario: Pad ring is filled

- **WHEN** the reference run's DEF is streamed
- **THEN** every `sg13g2_IOPad*`, `sg13g2_Corner`, `sg13g2_Filler*` and bondpad instance refers to a cell with geometry from its library GDS, and the bondpads carry the top-level pin labels

### Requirement: Merged macros cannot replace the design's cells

When a macro GDS is merged, a sub-cell of that macro whose name matches a cell already in the layout, or a sub-cell of another merged macro, SHALL NOT replace that cell. Only the macro's own top cell SHALL bind to the DEF's instances of it.

#### Scenario: Same-named via cells in a macro and in the DEF

- **GIVEN** the delay-line GDS contains a cell `VIA_Via1_YX_so` and the DEF's routing uses a via of the same name
- **WHEN** the DEF is streamed
- **THEN** the DEF's vias keep their own geometry and the delay line keeps its own

#### Scenario: Shared sub-cell names between SRAM sizes

- **GIVEN** two SRAM GDS files each contain a sub-cell `RM_IHPSG13_1P_BITKIT_CELL` with different content
- **WHEN** both are merged
- **THEN** each SRAM keeps its own version of that sub-cell

### Requirement: Empty instantiated cells fail the stream

The stream SHALL fail if any cell the DEF instantiates is empty, IO cells, corners, IO fillers and bondpads included. The IO allow-list SHALL be empty by default. The stream SHALL still log the allow-list and the count of empty allowed instances, which is zero by default. Empty sub-cells inside a macro's GDS SHALL NOT fail it.

#### Scenario: Pad ring has geometry

- **WHEN** the reference run's DEF is streamed
- **THEN** every `sg13g2_io` cell and bondpad instance refers to a cell with geometry, the log reports zero empty allowed instances, and the stream succeeds

#### Scenario: IO pads without GDS

- **GIVEN** the IO library's GDS has not been fetched
- **WHEN** the DEF is streamed
- **THEN** the stream exits non-zero, and the log names the empty IO cells or the missing GDS file

#### Scenario: A standard cell has no GDS

- **GIVEN** the DEF instantiates a cell that is in the LEF but missing from every merged GDS, and it is not on the IO allow-list
- **WHEN** the DEF is streamed
- **THEN** the stream exits non-zero and the log names that cell

#### Scenario: Empty sub-cells shipped inside an SRAM

- **GIVEN** an SRAM GDS contains sub-cells with no shapes, as shipped
- **WHEN** the DEF is streamed
- **THEN** those sub-cells do not fail the stream

### Requirement: Only the design's cells in the GDS

The GDS SHALL have exactly one top cell, `iguana_chip`. Library cells that the merged GDS files bring in but the design does not use SHALL NOT be in the output.

#### Scenario: Unused standard cells dropped

- **WHEN** the standard-cell GDS is merged and the design does not use `sg13g2_sighold`
- **THEN** the output GDS has no `sg13g2_sighold` cell and only one top cell

### Requirement: GDS layers follow the PDK

Routing, via and pin shapes SHALL be written on the PDK's drawing layers for their metal or via (the IHP SG13G2 GDS layer numbers). Top-level pin names SHALL be written as text on the PDK's text layer of the pin's metal.

#### Scenario: Pin labels on the top level

- **WHEN** the GDS is opened in KLayout with the PDK's layer properties
- **THEN** each top-level pin from the DEF has its shape on the metal's drawing layer and its name as a text on that metal's text layer

#### Scenario: Signoff DRC result unchanged against the probe

- **WHEN** the GDS of run `45365266924` is checked with the full-die KLayout DRC sweep used on 2026-11-24/25
- **THEN** the non-density results match that sweep's: 1,183,332 `Cnt.a` inside the SRAMs and 996/902/388/316 `Pas.a`/`Pas.b`/`M2.a`/`forbidden.PEmWind` inside the delay lines, and nothing outside the IP

### Requirement: KLayout tech pinned apart from the PDK views

The flow SHALL take IHP's KLayout DRC runner, rule decks, seal-ring PCell code and the `sg13g2_io` GDS from one pinned IHP-Open-PDK commit, fetched into a git-ignored directory by a single command. It SHALL NOT change the PDK submodule commit that the standard-cell, SRAM and technology views come from. The fetch SHALL be idempotent and SHALL fail if the fetched commit is not the pinned one.

#### Scenario: First fetch

- **GIVEN** a fresh checkout
- **WHEN** the KLayout tech command runs
- **THEN** the pinned commit's `run_drc.py`, rule decks, seal-ring code and `sg13g2_io` GDS are present, and the PDK submodule's commit is unchanged

#### Scenario: Fetch again

- **GIVEN** the KLayout tech is already present at the pinned commit
- **WHEN** the KLayout tech command runs again
- **THEN** it changes nothing and exits 0 without network access

#### Scenario: Pin moved

- **GIVEN** the KLayout tech directory holds a different commit than the pin
- **WHEN** the KLayout tech command runs
- **THEN** it fetches the pinned commit, or exits non-zero naming both commits

### Requirement: Seal the streamed GDS

The flow SHALL provide one command that wraps the streamed chip GDS in IHP's seal ring and writes a gzipped GDS with top cell `iguana_chip_sealed`. The seal ring SHALL enclose the DEF's die area plus a configurable margin on every side. The chip SHALL be placed inside the ring unchanged, as an instance of `iguana_chip`.

#### Scenario: Seal the flow's own GDS

- **GIVEN** `basilisk.gds.gz` and the DEF it was streamed from
- **WHEN** the seal command runs
- **THEN** it writes `basilisk.sealed.gds.gz` with top cell `iguana_chip_sealed`, which holds one instance of `iguana_chip` and one seal ring, and exits 0

#### Scenario: Ring follows the die

- **WHEN** the seal command runs with margin `m` on a DEF whose die area is `W × H`
- **THEN** the seal ring's outer box is `(W + 2m) × (H + 2m)`, and the die area lies centred inside it

#### Scenario: No streamed GDS

- **WHEN** the seal command runs and the streamed GDS does not exist
- **THEN** it exits non-zero naming the missing file, and writes nothing

### Requirement: Minimal DRC with an IP waiver list

The flow SHALL provide one command that runs IHP's minimum DRC rule set without density and FEOL rules on a finished GDS, using the pinned KLayout tech. The finished GDS is the sealed GDS by default, or the logo GDS when the caller names it. It SHALL write the KLayout report database and a summary. The summary SHALL count items per rule and SHALL classify each item as waived or not. An item is waived only when the waiver list, checked into the repository, names its rule for the macro the item lies in. Logo geometry is never waived. The command SHALL exit non-zero when any item is not waived.

#### Scenario: Only shipped IP items

- **GIVEN** the sealed GDS of the reference run
- **WHEN** the DRC command runs
- **THEN** every item falls under the waiver list, the summary reports zero non-waived items, and the command exits 0

#### Scenario: Pad ring items are waived per shipped cell

- **GIVEN** a minimal-DRC item inside an `sg13g2_io` cell or the bondpad, as shipped
- **WHEN** it is added to the waiver list
- **THEN** the waiver names that cell and rule, and gives its reason and evidence, like the delay-line waivers
- **AND** an item where two pad-ring cells abut, or between a pad-ring cell and top-level geometry, is not waived

#### Scenario: Logo GDS passes like the sealed GDS

- **GIVEN** the logo GDS of the reference run
- **WHEN** the DRC command runs on it
- **THEN** the summary reports zero non-waived items, with the same waived rules and counts as on the sealed GDS

#### Scenario: A violation in the design's own geometry

- **GIVEN** a sealed GDS with a spacing violation in the top-level routing
- **WHEN** the DRC command runs
- **THEN** the summary lists that item's rule and location as not waived, and the command exits non-zero

#### Scenario: A violation in the logo

- **GIVEN** a logo GDS with a logo feature below the TopMetal2 minimum spacing to the power grid
- **WHEN** the DRC command runs on it
- **THEN** the summary lists that item as not waived, and the command exits non-zero

#### Scenario: A waived rule outside its macro

- **GIVEN** an `M2.a` item that lies in a standard cell or in top-level geometry, not in the delay line
- **WHEN** the DRC command runs
- **THEN** that item is not waived

#### Scenario: Waiver list and report disagree on rule names

- **WHEN** the waiver list names a rule that the rule set does not define
- **THEN** the summary reports the unknown rule, and the command exits non-zero

### Requirement: DRC result is comparable with the probe baseline

The summary SHALL state, for each waived rule and macro, whether items were found. A rule outside the waiver list that has items SHALL be listed with its count and the first locations. This lets a run be compared with the 2026-11-24/25 tiled-probe result by rule and location, even where the item counts differ because the runner checks hierarchically.

#### Scenario: Compare with the probe

- **GIVEN** the DRC summary of run `45365266924`'s sealed GDS
- **WHEN** it is compared with the probe result (`Pas.a`, `Pas.b`, `M2.a`, `forbidden.PEmWind` in the delay line; nothing else among the rules this check runs; the probe's SRAM `Cnt.a` is FEOL, which this check does not run)
- **THEN** the same rules appear in the same macros, and the summary names any rule present in only one of the two

### Requirement: Logo on top metal

The flow SHALL provide one command that places a logo on the top routing metal (TopMetal2) of the sealed GDS. It SHALL write a new GDS with one top cell that contains the sealed design unchanged plus the logo cell. The logo SHALL be made of separate square features on a fixed grid. A feature that would come within the configured spacing of existing top-metal geometry SHALL be left out whole, never clipped. The artwork SHALL come from a fixed path in the repository. When no artwork is there, a checked-in placeholder SHALL be used, and the command SHALL say so. The command SHALL report the features placed and left out, and the logo's metal area.

#### Scenario: Logo merged into the sealed GDS

- **GIVEN** the sealed GDS of P&R run `45365266924` and logo artwork
- **WHEN** the logo command runs
- **THEN** it writes the logo GDS, whose top cell contains `iguana_chip_sealed` with every shape and instance unchanged plus a logo cell holding only TopMetal2 shapes, and it reports the placed and rejected feature counts

#### Scenario: Logo clear of existing top metal

- **GIVEN** the logo GDS from the logo command
- **WHEN** every logo shape is compared with the sealed design's TopMetal2 shapes
- **THEN** no logo shape overlaps them or lies closer than the configured spacing

#### Scenario: No artwork supplied

- **WHEN** the logo command runs and the artwork path is empty
- **THEN** it uses the placeholder, says so in its output, and still writes the logo GDS

#### Scenario: No sealed GDS

- **WHEN** the logo command runs and the sealed GDS does not exist
- **THEN** it exits non-zero naming the missing file, and writes nothing

### Requirement: Die render

The flow SHALL provide one command that renders the logo GDS into images with one colour per routing layer. It SHALL write PNG, JPEG and PDF files. It SHALL also write a version annotated with module outlines and labels traced from the routed DEF, aligned with the GDS. The modules SHALL include the CVA6 core, the Keccak CV-X-IF coprocessor and the Keccak MMIO accelerator. Outlined regions SHALL NOT overlap. A block nested in an outlined module, such as the SRAM macros inside CVA6 and the LLC, is drawn as part of that module. The colours, resolution and module list SHALL come from a checked-in project file, not from code.

#### Scenario: Render of a routed run

- **GIVEN** the logo GDS and the final DEF of the reference run
- **WHEN** the render command runs
- **THEN** it writes the plain and the annotated images in PNG, JPEG and PDF, showing the whole sealed die with the pad ring and the logo, and the annotated image outlines and labels each configured module where the DEF places it

#### Scenario: Thesis figure

- **WHEN** the change is complete
- **THEN** the repository holds the plain and the annotated die render of the reference run's layout under `docs/figures/die/`, with the run and the commit they came from, replacing the renders of run `45365266924`
