# Proposal

## Why

A P&R dispatch with `stop_after` set to a stage before `grt` (for example a floorplan-only check) always ends red, even when every stage it ran passed. Run 46838158408, the `public-io-ring` floorplan check, is an example: the floorplan was fine, but the lane failed because the run deliberately stopped before the gate. A red run that is actually fine trains people to ignore red runs, and you can only tell it apart from a real failure by reading `pnr_status.log`.

The rule exists so that a green run always means "through global routing". That still holds, provided a deliberate early stop is clearly labelled and can never pass for a full run.

## What Changes

- **Driver** (`run_pnr.sh`): when the run stops because of `PNR_STOP_AFTER` before the gate stage, and every stage it ran (or restored) passed, the driver exits 0 instead of 1. It prints a `::notice::` saying the gate was not reached. A failing stage before the gate still exits non-zero. The gate stays fixed at `grt` and is still not a dispatch input. A stop from restored checkpoints alone now also writes a `stop-after` status row.
- **Lane** (`pnr.yml`): the stage-status summary adds a "Stopped early" line naming the stage and saying the gate was not reached, so this is not a full-flow result. The `stop_after` input's description and the step's comment say so too.
- Flow stages touched: **backend** (P&R driver) and **CI** (P&R lane). No change to RTL, sim, synth or sw.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `ci-pipeline`: the P&R dispatch requirement. A run that `stop_after` deliberately stops before the gate, with every stage up to that point passed, now exits 0 and is labelled as stopped early, instead of exiting non-zero.

## Impact

- `target/ihp13/openroad/run_pnr.sh`: the exit logic and its header comment.
- `.github/workflows/pnr.yml`: the `stop_after` input description, the run-step comment and the stage-status summary.
- `docs/pnr-pipeline.md`: the description of `PNR_STOP_AFTER`.
- `scripts/sha3_ppa.py` already reads `stop-after` rows and labels such runs. It needs no change, but a check confirms that.
- Scheduled and tag runs are unaffected: they never set `stop_after`.
