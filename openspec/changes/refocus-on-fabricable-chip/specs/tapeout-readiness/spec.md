# Spec Delta

## Purpose

Defines when a place-and-route run of the SoC counts as a tapeout candidate: a chip IHP can fabricate that works at a stated clock. It covers the timing, routing, signoff DRC and retention criteria, and the check that reports them for a named run.

## ADDED Requirements

### Requirement: A tapeout candidate meets every readiness criterion

A P&R run SHALL be called a tapeout candidate only when it meets every criterion in this capability: timing, routing, signoff DRC, functional check and retention. A run that meets some criteria but not all SHALL NOT be called a candidate, in the project's documentation or anywhere else. The project SHALL keep one record of the current candidate. If there is none, the record SHALL say so and give each criterion's status for the most recent run that was checked.

#### Scenario: No run meets every criterion

- **WHEN** the most recent checked run meets the DRC criterion but fails setup timing
- **THEN** the record states that there is no tapeout candidate, names that run, and lists timing as failed and DRC as met

#### Scenario: A candidate is recorded

- **WHEN** a run meets every criterion
- **THEN** the record names the run, its commit, its system clock period and the location of its retained GDS, and lists every criterion as met

### Requirement: The system clock period is set in one place

The system clock period SHALL be set in one place in the timing constraints. Every derived constraint, including the I/O delays of the Hyperbus and serial-link interfaces, SHALL follow from it. A path SHALL be excluded from timing analysis only by a constraint that the timing constraints document with its reason.

#### Scenario: Period change carries the I/O constraints

- **WHEN** the system clock period is changed
- **THEN** the I/O delays derived from it change with it, and no separately written period value remains in the timing constraints

#### Scenario: An undocumented exception

- **WHEN** the timing constraints declare a false path or multicycle path without a comment giving its reason
- **THEN** the timing criterion fails and names the constraint

### Requirement: Timing is met after the final stage

A candidate SHALL have zero setup and zero hold violations in every clock group in the `final` stage's post-route timing report, at the stated system clock period. Setup SHALL be met at the PDK's slow corner, and hold at its fast corner. Results taken at an earlier stage, such as global routing, SHALL NOT be used for this criterion.

#### Scenario: Setup met, hold violated

- **WHEN** post-route analysis shows setup slack of zero or more in every group, but a negative hold slack on a Hyperbus output path
- **THEN** the timing criterion fails and names the path group, the endpoint and the slack

#### Scenario: Only global-route timing available

- **WHEN** a run's `final` stage did not complete, so only global-route timing exists
- **THEN** the timing criterion is reported as not evaluated, not as met

### Requirement: The routed design is complete and antenna-clean

A candidate's detailed routing SHALL end with zero violations as reported by the router. Its antenna check after repair SHALL report zero violating nets and zero violating pins. Its `final` stage SHALL complete and produce the routed DEF from which the GDS is streamed.

#### Scenario: Router stops with violations left

- **WHEN** detailed routing reaches its iteration budget with violations remaining
- **THEN** the routing criterion fails and gives the router's final count and iteration count

#### Scenario: Routing converged but final did not run

- **WHEN** detailed routing reports zero violations, but the `final` stage did not complete
- **THEN** the routing criterion fails and names the missing stage

### Requirement: Signoff DRC is clean on the filled GDS

A candidate's GDS SHALL be the run's sealed GDS, with the logo when one is configured, after metal and Activ fill. On that GDS, every part of the full signoff DRC SHALL finish, with none timed out, and SHALL report zero items that the waiver list does not cover. Each waiver that applies SHALL carry its evidence, as the waiver list already requires. The minimal DRC alone SHALL NOT satisfy this criterion.

#### Scenario: A net-based part times out

- **WHEN** full DRC on the filled GDS finishes every part except the antenna part, which reaches its time limit
- **THEN** the DRC criterion fails and names the timed-out part, even if every finished part is clean

#### Scenario: Clean full DRC

- **WHEN** every full-DRC part finishes and the summary lists no unwaived item
- **THEN** the DRC criterion is met, and the record names the signoff run that produced the summary

### Requirement: The candidate's sources pass the functional check

The commit a candidate was built from SHALL pass the fast lane's SoC simulation, including the coprocessor's known-answer program, and the coprocessor's unit testbenches.

#### Scenario: Built from a failing commit

- **WHEN** the commit of an otherwise clean run fails `sim-soc` on the fast lane
- **THEN** the functional criterion fails and names the failing job

### Requirement: Candidate outputs outlive the artifact window

A candidate's GDS and the reports the check reads SHALL be stored where they outlive the CI artifact retention period, and the record SHALL give their location. A run whose outputs have expired SHALL NOT be called a candidate.

#### Scenario: Artifacts about to expire

- **WHEN** a run meets every other criterion and its CI artifacts expire in less than 30 days
- **THEN** its GDS and reports are copied to the project's durable storage before the run is recorded as a candidate

### Requirement: The readiness check reports each criterion for a named run

The project SHALL provide one command that takes a P&R run, and the signoff run of its GDS when there is one, and reports each criterion as met, failed or not evaluated, with the figures behind that result. It SHALL exit with success only when every criterion is met. It SHALL read the runs' own reports and status files, and SHALL NOT need to re-run any flow stage.

#### Scenario: Check a run without a signoff run

- **WHEN** the check is given a P&R run and no signoff run
- **THEN** it reports the DRC criterion as not evaluated, reports the other criteria from the P&R run's outputs, and exits with failure

#### Scenario: Check the current best run

- **WHEN** the check is given run `51096248599`
- **THEN** it reports the routing criterion as failed, naming the missing `final` stage, reports the timing criterion as not evaluated for the same reason, and exits with failure
