# Spec Delta

## ADDED Requirements

### Requirement: The final stage reports post-route timing per corner

The `final` stage SHALL write a timing report of the routed design, with propagated clocks and parasitics extracted from the detailed routes. For setup at the PDK's slow corner, and for hold at its fast corner, the report SHALL give the design's WNS and TNS, and the worst slack and the worst path of every path group. It SHALL state the extraction method and the corner files used.

#### Scenario: Routed run reaches final

- **WHEN** a run's `final` stage completes
- **THEN** its reports contain the post-route setup figures at the slow corner and hold figures at the fast corner for every clock group, each with its worst path's start and end points

### Requirement: Post-route timing is never estimated silently

When extraction or the timing report cannot run, the `final` stage SHALL record that post-route timing was not computed, and why, in the run's status and its log. It SHALL NOT fall back to estimated parasitics, and SHALL still write the routed DEF.

#### Scenario: Extraction unavailable

- **WHEN** parasitic extraction fails or its rules file is missing
- **THEN** the status file and the stage log state that post-route timing was not computed and why, no setup or hold figure is written for that run, and the DEF is still written

### Requirement: Timing analysis includes the PDK's slow corner

The `final` stage's timing set-up SHALL define the PDK's slow corner alongside the typical and fast corners. Stages that optimise or repair SHALL keep the typical and fast corners only, because their commands act on every defined corner.

#### Scenario: Corners defined

- **WHEN** the `final` stage loads its technology set-up
- **THEN** a slow, a typical and a fast corner are defined, each with the standard-cell, SRAM and I/O libraries for that corner

#### Scenario: Repair stages are unchanged

- **WHEN** any stage from `floorplan` to `drt` loads its technology set-up
- **THEN** only the typical and fast corners are defined, as before this change

### Requirement: Each corner loads that corner's cell libraries

Each corner SHALL load that corner's library for the standard cells, the SRAM macros and the I/O cells. Where the pinned PDK ships no view of a cell library for a corner, the flow SHALL load the typical view and log the substitution.

#### Scenario: A slow view is missing

- **WHEN** the pinned PDK has no slow-corner library for the I/O cells
- **THEN** the slow corner loads the I/O cells' typical library, and the flow's log names the substitution
