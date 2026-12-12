## ADDED Requirements

### Requirement: Metal and Activ fill of the finished GDS

The flow SHALL provide one command that adds the pinned KLayout tech's Metal, TopMetal, Activ and GatPoly fill to a finished GDS: the logo GDS when one exists, else the sealed GDS, or the one the caller names. Fill SHALL be placed only inside the seal ring and only on filler datatypes; drawing layers SHALL stay unchanged. The command SHALL log the input, fill shapes per layer and runtime, and SHALL exit non-zero when the input has no seal ring or the filler fails.

#### Scenario: Fill the reference run's logo GDS

- **GIVEN** the logo GDS of the reference run
- **WHEN** the fill command runs
- **THEN** it writes `basilisk.filled.gds.gz` with the same top cell, and the log names the input and gives the fill shape counts per layer

#### Scenario: Drawing layers are untouched

- **GIVEN** a GDS and its filled version
- **WHEN** the drawing layers of the two are compared
- **THEN** they are identical; only filler datatypes differ

#### Scenario: No seal ring

- **GIVEN** a GDS with no seal ring, such as the streamed but unsealed GDS
- **WHEN** the fill command runs on it
- **THEN** it exits non-zero and says the GDS has no seal ring

### Requirement: Full DRC in separate parts with time-limited net-based checks

One command SHALL run IHP's full DRC on a filled GDS: every rule table, density, antenna and the extra rules, each as a part with its own report. The net-based parts (`nwell`, `nbulay`, antenna) SHALL run under a caller-set time limit and be recorded as timed out on reaching it; other parts SHALL run to completion. One summary SHALL cover all parts. The command SHALL exit non-zero on a failed or unfinished non-net-based part, or an item not waived.

#### Scenario: Every part finishes

- **GIVEN** the filled GDS of the reference run
- **WHEN** the full DRC command runs and every part finishes within its limits
- **THEN** the summary lists every part with its status, runtime and item count, and classifies every item

#### Scenario: A net-based part times out

- **GIVEN** the `nwell` table runs past its time limit
- **WHEN** the full DRC command finishes
- **THEN** the summary records `nwell` as timed out with its limit, the other parts' results are complete, and a timed-out net-based part alone does not make the command exit non-zero

#### Scenario: A required part crashes

- **GIVEN** one of the non-net-based tables crashes
- **WHEN** the full DRC command finishes
- **THEN** the summary records that table as failed, and the command exits non-zero

#### Scenario: Density is checked on the filled GDS

- **GIVEN** the filled GDS of the reference run
- **WHEN** the full DRC command runs
- **THEN** the density part reports per-layer results that come from the fill, and its items are classified like any other

### Requirement: Full DRC result on record

The full DRC summary SHALL classify every item as waived or not, with the minimal check's macro rule, and give the count, first locations and macro for each rule with items not waived. A signoff result SHALL be recorded in the planning docs: GDS checked, runtime and peak memory of fill and each part, part statuses, and counts by rule. Each rule with items not waived SHALL be fixed or tracked by a linked issue. Zero items not waived is the target, not a condition for recording.

#### Scenario: Summary lists what is not waived

- **GIVEN** a full DRC run with items not waived for rule `X` in top-level geometry
- **WHEN** the summary is written
- **THEN** it gives rule `X`'s count, its first locations and "top level" as where they lie

#### Scenario: Open findings are tracked

- **GIVEN** a full DRC run that reports items that are not waived for rule `X`
- **WHEN** the result is recorded
- **THEN** rule `X` appears with its count and an issue link, and no item is left unclassified

## MODIFIED Requirements

### Requirement: Minimal DRC with an IP waiver list

The flow SHALL provide one command that runs IHP's minimum DRC rule set without density and FEOL rules on a finished GDS, using the pinned KLayout tech. The finished GDS is the sealed GDS by default, or the logo GDS when the caller names it. It SHALL write the KLayout report database and a summary. The summary SHALL count items per rule and SHALL classify each item as waived or not. An item is waived only when the waiver list, checked into the repository, names its rule for the macro the item lies in. The list is shared with the full DRC. Each waiver SHALL say which checks it applies to: the minimal check, the full check, or both. Both is the default. The minimal check SHALL use only the waivers that apply to it. Logo geometry and fill are never waived. The command SHALL exit non-zero when any item is not waived.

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

- **WHEN** a waiver that applies to the minimal check names a rule that the minimal rule set does not define
- **THEN** the summary reports the unknown rule, and the command exits non-zero

#### Scenario: A full-only waiver does not affect the minimal check

- **GIVEN** a waiver for the SRAMs' `Cnt.a`, a FEOL rule, that applies only to the full check
- **WHEN** the minimal DRC command runs
- **THEN** that waiver is neither used nor reported as an unknown rule, and the result is the same as without it
