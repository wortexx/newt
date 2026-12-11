# Tasks

## 1. Driver

- [x] 1.1 **[edit]** In `target/ihp13/openroad/run_pnr.sh`:
  - set `stopped_early=1` when `stop_here` ends the loop before the gate, both after a run stage and from a restored checkpoint (the latter now also writes a `stop-after` status row);
  - at the end, when the gate was not reached, keep `overall_rc` at 0 if `stopped_early` is set and no stage failed, and print a `::notice::` naming the stop stage and the gate;
  - update the `PNR_STOP_AFTER` header comment.

  Verify (cheap, no EDA): `bash -n`, and the dry-run plus stub-stage checks in 1.2.
- [x] 1.2 **[edit]** Check the exit codes with stub stages (`PNR_DRY_RUN=1` returns before the gate logic, so it is not enough):
  - stop before the gate, all stages pass → 0 and the notice;
  - stop before the gate from checkpoints → 0 and a `stop-after` row;
  - a stage fails before the stop stage → 1;
  - no stop, gate passes → 0 (unchanged).

## 2. Lane and docs

- [x] 2.1 **[edit]** In `.github/workflows/pnr.yml`: the `stop_after` input description, the run-step comment, and a "Stopped early" line in the stage-status summary when the status log's `stop-after` row names a stage before `grt`. Verify: the YAML parses (`actionlint` is not installed here), and the summary snippet, run against sample status logs, prints the line for a `floorplan` stop and for a restored `pre_place` stop, and prints nothing for a `grt` or `drt` stop.
- [x] 2.2 **[edit]** Update `PNR_STOP_AFTER`'s description in `docs/pnr-pipeline.md`. Check that `scripts/sha3_ppa.py` still labels a `stop-after` run (it reads the row, not the exit code).
- [x] 2.3 **[lane]** The next floorplan-only dispatch (`public-io-ring`'s next VM run) ends green with the "Stopped early" line. Verify on that run.
  Run 46930588593 (`stop_after=floorplan`, 2026-12-02): conclusion `success`, status log `floorplan ok` then `floorplan stop-after`, and the job log has the `stopped after 'floorplan' … not a full-flow result` notice.

## 3. Validate

- [x] 3.1 `openspec validate pass-deliberate-early-stops --strict`.
