## ADDED Requirements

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

- **GIVEN** the logo GDS and the final DEF of P&R run `45365266924`
- **WHEN** the render command runs
- **THEN** it writes the plain and the annotated images in PNG, JPEG and PDF, showing the whole sealed die with the logo, and the annotated image outlines and labels each configured module where the DEF places it

#### Scenario: Thesis figure

- **WHEN** the change is complete
- **THEN** the repository holds the plain and the annotated die render of run `45365266924`'s layout under `docs/figures/die/`, with the run and the commit they came from

## MODIFIED Requirements

### Requirement: Minimal DRC with an IP waiver list

The flow SHALL provide one command that runs IHP's minimum DRC rule set without density and FEOL rules on a finished GDS, using the pinned KLayout tech. The finished GDS is the sealed GDS by default, or the logo GDS when the caller names it. It SHALL write the KLayout report database and a summary. The summary SHALL count items per rule and SHALL classify each item as waived or not. An item is waived only when the waiver list, checked into the repository, names its rule for the macro the item lies in. Logo geometry is never waived. The command SHALL exit non-zero when any item is not waived.

#### Scenario: Only shipped IP items

- **GIVEN** the sealed GDS of P&R run `45365266924`
- **WHEN** the DRC command runs
- **THEN** every item falls under the waiver list (delay line `Pas.a`, `Pas.b`, `M2.a`, `forbidden.pemwind`), the summary reports zero non-waived items, and the command exits 0

#### Scenario: Logo GDS passes like the sealed GDS

- **GIVEN** the logo GDS of P&R run `45365266924`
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
