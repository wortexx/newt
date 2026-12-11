# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: Empty instantiated cells fail the stream except allowed IO cells`
- TO: `### Requirement: Empty instantiated cells fail the stream`

## MODIFIED Requirements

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

### Requirement: Cells carry their own geometry

Every cell the DEF instantiates SHALL appear in the GDS with the geometry from its library or macro GDS. That covers the standard cells, every SRAM size the floorplan can place, the Hyperbus delay line, the `sg13g2_io` pad, corner and filler cells, and the bondpad. Routing, special routing (the power grid) and vias SHALL come from the DEF.

#### Scenario: Standard cells, SRAMs and delay line are filled

- **WHEN** the reference run's DEF is streamed
- **THEN** no instance of a standard cell, an `RM_IHPSG13_1P_*` SRAM or `delay_line_D4_O1_6P000` refers to an empty cell

#### Scenario: Pad ring is filled

- **WHEN** the reference run's DEF is streamed
- **THEN** every `sg13g2_IOPad*`, `sg13g2_Corner`, `sg13g2_Filler*` and bondpad instance refers to a cell with geometry from its library GDS, and the bondpads carry the top-level pin labels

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

### Requirement: Die render

The flow SHALL provide one command that renders the logo GDS into images with one colour per routing layer. It SHALL write PNG, JPEG and PDF files. It SHALL also write a version annotated with module outlines and labels traced from the routed DEF, aligned with the GDS. The modules SHALL include the CVA6 core, the Keccak CV-X-IF coprocessor and the Keccak MMIO accelerator. Outlined regions SHALL NOT overlap. A block nested in an outlined module, such as the SRAM macros inside CVA6 and the LLC, is drawn as part of that module. The colours, resolution and module list SHALL come from a checked-in project file, not from code.

#### Scenario: Render of a routed run

- **GIVEN** the logo GDS and the final DEF of the reference run
- **WHEN** the render command runs
- **THEN** it writes the plain and the annotated images in PNG, JPEG and PDF, showing the whole sealed die with the pad ring and the logo, and the annotated image outlines and labels each configured module where the DEF places it

#### Scenario: Thesis figure

- **WHEN** the change is complete
- **THEN** the repository holds the plain and the annotated die render of the reference run's layout under `docs/figures/die/`, with the run and the commit they came from, replacing the renders of run `45365266924`
