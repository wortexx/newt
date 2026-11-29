# Spec Delta

## ADDED Requirements

### Requirement: KLayout tech pinned apart from the PDK views

The flow SHALL take IHP's KLayout DRC runner, rule decks and seal-ring PCell code from one pinned IHP-Open-PDK commit, fetched into a git-ignored directory by a single command. It SHALL NOT change the PDK commit that the standard-cell, SRAM, IO and technology views come from. The fetch SHALL be idempotent and SHALL fail if the fetched commit is not the pinned one.

#### Scenario: First fetch

- **GIVEN** a fresh checkout
- **WHEN** the KLayout tech command runs
- **THEN** the pinned commit's `run_drc.py`, rule decks and seal-ring code are present, and the PDK submodule's commit is unchanged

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

The flow SHALL provide one command that runs IHP's minimum DRC rule set without density and FEOL rules on the sealed GDS, using the pinned KLayout tech. It SHALL write the KLayout report database and a summary. The summary SHALL count items per rule and SHALL classify each item as waived or not. An item is waived only when the waiver list, checked into the repository, names its rule for the macro the item lies in. The command SHALL exit non-zero when any item is not waived.

#### Scenario: Only shipped IP items

- **GIVEN** the sealed GDS of P&R run `45365266924`
- **WHEN** the DRC command runs
- **THEN** every item falls under the waiver list (delay line `Pas.a`, `Pas.b`, `M2.a`, `forbidden.pemwind`), the summary reports zero non-waived items, and the command exits 0

#### Scenario: A violation in the design's own geometry

- **GIVEN** a sealed GDS with a spacing violation in the top-level routing
- **WHEN** the DRC command runs
- **THEN** the summary lists that item's rule and location as not waived, and the command exits non-zero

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
