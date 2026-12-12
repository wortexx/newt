## ADDED Requirements

### Requirement: Signoff lane runs on demand from a P&R run's GDS

The system SHALL provide a signoff lane that runs only when dispatched by hand. The dispatch SHALL name a P&R lane run; the lane SHALL take that run's finished GDS (logo, else sealed, or as selected) from its artifacts and run fill and full DRC on the self-hosted runner, or reuse the filled GDS of an earlier signoff run the dispatch names. A missing or expired artifact SHALL fail the lane before fill, naming it. The lane SHALL NOT run any P&R stage or change any checkpoint.

#### Scenario: Dispatch on the reference run

- **WHEN** the signoff lane is dispatched with the reference P&R run's ID
- **THEN** it downloads that run's logo GDS, fills it, and runs full DRC on the filled GDS

#### Scenario: Named run has no finished GDS

- **WHEN** the signoff lane is dispatched with a P&R run that has no `basilisk-pnr-artwork` or `basilisk-pnr-drc` artifact, or whose artifacts have expired
- **THEN** the lane fails before fill and states which artifact is missing

#### Scenario: Rerun DRC on an earlier fill

- **WHEN** the signoff lane is dispatched naming an earlier signoff run's filled GDS
- **THEN** it downloads that filled GDS, does not fill again, and runs full DRC on it

#### Scenario: Not a per-change gate

- **WHEN** a pull request is opened or a commit is pushed to `main`
- **THEN** the signoff lane does not run, nor on a tag or schedule

### Requirement: Signoff lane shares the VM with the synth and P&R lanes

The signoff lane SHALL start the runner VM before its job and deallocate it afterwards, whatever the job's outcome, but not while a synth, P&R or other signoff job is running or queued. The P&R lane's stop step and the idle-VM watchdog SHALL count signoff runs as activity. Signoff jobs SHALL queue behind other jobs on the runner rather than fail, and the lane SHALL reach Azure only through the existing OIDC identity.

#### Scenario: P&R run ends during a signoff run

- **WHEN** a P&R run's stop step runs while a signoff job is running or queued on the runner
- **THEN** the VM stays up, and the signoff job is not interrupted

#### Scenario: Watchdog during a signoff run

- **WHEN** the idle-VM watchdog fires while a signoff run is in progress
- **THEN** it does not deallocate the VM

#### Scenario: Signoff run ends with the runner free

- **WHEN** the signoff job ends, by success, failure, timeout or cancellation, and no other job is running or queued on the runner
- **THEN** the lane's stop step deallocates the VM

### Requirement: Signoff lane publishes the filled GDS and the full DRC result

The signoff lane SHALL upload the filled GDS, fill log, part reports and the full DRC summary as an artifact with bounded retention, whatever the outcome. The run summary SHALL name the source run and GDS and give fill runtime, each part's status, runtime and item count, and the totals. The job SHALL fail on a failed fill, a failed or unfinished non-net-based part, or an item not waived, not on a timed-out net-based part alone. It SHALL never gate merges.

#### Scenario: Clean result

- **WHEN** fill succeeds and every DRC item is waived
- **THEN** the job succeeds, the artifact holds the filled GDS and reports, and the summary shows zero items not waived

#### Scenario: Items not waived

- **WHEN** full DRC reports items that are not waived
- **THEN** the job fails, the summary lists the rules with counts, and the artifact is still uploaded

#### Scenario: Net-based part times out

- **WHEN** the `nwell` table reaches its time limit and every other part finishes with no item that is not waived
- **THEN** the job succeeds, and the summary marks `nwell` as timed out with its limit
