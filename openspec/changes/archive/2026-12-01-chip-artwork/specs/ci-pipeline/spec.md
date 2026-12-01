## ADDED Requirements

### Requirement: P&R lane publishes the logo GDS and the die render

When the lane has sealed a GDS, it SHALL merge the logo into it and render the result. It SHALL upload the logo GDS, the logo geometry report and the render images as a workflow artifact separate from the DRC artifact, with bounded retention. The run summary SHALL state whether the logo was merged, with how many features, and whether the render was written. A failed logo or render step SHALL be reported in the summary and SHALL NOT change the run's result. Without a sealed GDS, the lane SHALL skip both steps.

#### Scenario: Routed run publishes the artwork

- **WHEN** a P&R run produces `basilisk.sealed.gds.gz`
- **THEN** a `basilisk-pnr-artwork` artifact with `basilisk.logo.gds.gz`, the logo geometry report and the plain and annotated render images is downloadable from the run, and the summary states the logo feature count

#### Scenario: Logo step fails

- **GIVEN** the P&R flow exits 0 and the GDS was sealed
- **WHEN** the logo merge fails
- **THEN** the run is not marked failed, the summary names the failure, the DRC runs on the sealed GDS, and the render step is skipped

#### Scenario: No sealed GDS

- **WHEN** a P&R run ends without `basilisk.sealed.gds.gz`
- **THEN** the logo and render steps do not run, and the summary says they were skipped

## MODIFIED Requirements

### Requirement: P&R lane publishes the sealed GDS and the minimal DRC result

When the lane has streamed a GDS, it SHALL seal it and run the minimal DRC on the finished GDS. The finished GDS is the logo GDS when the logo step succeeded, and the sealed GDS otherwise. It SHALL upload the sealed GDS, the DRC report database and the DRC summary as a workflow artifact with bounded retention. The run summary SHALL state the number of non-waived DRC items and which GDS was checked. A failed seal or DRC step, or non-waived items, SHALL be reported in the summary and SHALL NOT change the P&R run's result. Without a streamed GDS, the lane SHALL skip both steps.

#### Scenario: Routed run publishes the sealed GDS and DRC

- **WHEN** a P&R run produces `basilisk.gds.gz`
- **THEN** a `basilisk-pnr-drc` artifact with `basilisk.sealed.gds.gz`, the report database and the summary is downloadable from the run, and the run summary states the count of non-waived DRC items and the GDS they came from

#### Scenario: DRC checks the logo GDS

- **GIVEN** the logo step merged the logo
- **WHEN** the DRC step runs
- **THEN** it checks `basilisk.logo.gds.gz`, and the summary says so

#### Scenario: DRC finds non-waived items

- **GIVEN** the P&R flow exits 0 and the GDS was streamed and sealed
- **WHEN** the minimal DRC reports non-waived items
- **THEN** the run is not marked failed, the summary states the count and the first rules, and the artifact is still uploaded

#### Scenario: No streamed GDS

- **WHEN** a P&R run ends without `basilisk.gds.gz`
- **THEN** the seal and DRC steps do not run, and the summary says they were skipped
