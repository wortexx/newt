# Spec Delta

## ADDED Requirements

### Requirement: P&R lane publishes the sealed GDS and the minimal DRC result

When the lane has streamed a GDS, it SHALL seal it and run the minimal DRC on the sealed GDS. It SHALL upload the sealed GDS, the DRC report database and the DRC summary as a workflow artifact with bounded retention. The run summary SHALL state the number of non-waived DRC items. A failed seal or DRC step, or non-waived items, SHALL be reported in the summary and SHALL NOT change the P&R run's result. Without a streamed GDS, the lane SHALL skip both steps.

#### Scenario: Routed run publishes the sealed GDS and DRC

- **WHEN** a P&R run produces `basilisk.gds.gz`
- **THEN** a `basilisk-pnr-drc` artifact with `basilisk.sealed.gds.gz`, the report database and the summary is downloadable from the run, and the run summary states the count of non-waived DRC items

#### Scenario: DRC finds non-waived items

- **GIVEN** the P&R flow exits 0 and the GDS was streamed and sealed
- **WHEN** the minimal DRC reports non-waived items
- **THEN** the run is not marked failed, the summary states the count and the first rules, and the artifact is still uploaded

#### Scenario: No streamed GDS

- **WHEN** a P&R run ends without `basilisk.gds.gz`
- **THEN** the seal and DRC steps do not run, and the summary says they were skipped
