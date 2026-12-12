## Why

Phase 19 Stage D (`docs/infra-plan.md`) is the last chip-finishing step before the GDS could go to a shuttle. The die has no fill, so it cannot meet IHP's density rules. The only DRC on record is the minimal rule set with FEOL, density, antenna, offgrid, angle and the extra rules all off. Stage C closed on 2026-12-10 with reference run `48740858196`, whose logo GDS is now the finished layout. Stage D starts from that GDS. Its P&R artifacts expire 30 days after the run (around 2027-01-10).

## What Changes

- **Metal and Activ fill** with IHP's own KLayout filler (`tech/scripts/filler.py` and its three `sg13g2_filler_*.lym` macros from the pinned KLayout tech, the way croc runs it). It runs on the finished GDS, the logo GDS by default, after seal and logo, because the filler fills inside the seal ring and must see the logo's TopMetal2. New `make fill`, writing `basilisk.filled.gds.gz`.
- **Full DRC** of the filled GDS with IHP's `run_drc.py`, run as separate parts:
  - every rule table, run one table at a time, FEOL included;
  - density;
  - antenna;
  - the extra rule set (`sg13g2_maximal`);
  - offgrid and angle.
  Three net-based checks, the `nwell` and `nbulay` tables and antenna, build chip-wide connectivity, and FEOL connectivity alone ran 23.5 h without finishing on this die. Each of these runs under its own time limit and is recorded as finished or timed out. Every other part must finish. New `make drc-full`, writing `out/drc-full/` with a summary over every part.
- **Waivers scoped by check.** Each entry in `drc-waivers.yaml` gains an optional `checks` field (`minimal`, `full`). FEOL-only IP items, such as the SRAMs' `Cnt.a` bar contacts, are waived for the full check without breaking the minimal check's "unknown rule" guard. New entries for shipped IP (SRAM, `sg13g2_io`, bondpad, delay line) need evidence, as before.
- **Signoff lane.** New `.github/workflows/signoff.yml`, dispatch only, on the self-hosted VM. It takes a P&R run ID, downloads that run's finished GDS, runs fill and full DRC, uploads the filled GDS and the reports, and writes a run summary. It starts and deallocates the VM like the P&R lane. `pnr.yml`'s stop guard and `vm-watchdog.yml` count its runs as activity.
- **Result on record.** A signoff run on `48740858196`'s logo GDS. Every item is either waived with evidence, or listed as an open finding with a GitHub issue. The infra plan's Stage D entry records the runtimes, peak memory, fill densities and per-check counts. Zero non-waived items is the target, but not required to close Stage D.

Non-goals: LVS (not in croc's flow either; its own item), re-extracting parasitics or re-quoting PPA with fill, fixing the open findings themselves, and tiling the net-based checks.

Flow stages touched: **backend (chip finishing, KLayout)** and **CI** (a new self-hosted lane, plus changes to the stop guard in `pnr.yml` and in `vm-watchdog.yml`). RTL, sim, synth and sw are not touched, and no P&R input moves, so no synth cache key or checkpoint is invalidated.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `chip-finishing`: adds fill and full DRC with time-limited net-based checks. Waivers become scoped to the minimal or full check (modifies "Minimal DRC with an IP waiver list").
- `ci-pipeline`: adds the dispatch-only signoff lane, which shares the VM with the synth and P&R lanes. Its runs keep both the P&R stop step and the watchdog from deallocating the VM.

## Impact

- **New files:**
  - `target/ihp13/klayout/scripts/fill.sh` and `scripts/drc_full.sh`
  - `.github/workflows/signoff.yml`
- **Changed files:**
  - `target/ihp13/klayout/klayout.mk`: `fill`, `drc-full` and their clean targets.
  - `scripts/drc_summary.py`: reads several reports, honours the waiver `checks` scope, reports parts that timed out.
  - `drc-waivers.yaml`: scoped entries plus new IP entries.
  - `.github/workflows/pnr.yml` and `vm-watchdog.yml`: guards.
  - `docs/pnr-pipeline.md`, `docs/infra-plan.md` Stage D, and `AGENTS.md`'s command reference.
- **Tools:** no new tools; KLayout, Python and the pinned IHP tech (`e73adb40`) are already in `newt-eda`. If the filler needs environment variables (`PDK_ROOT`, `PDK`, the KLayout tech path), `fill.sh` sets them.
- **Compute:** one VM job of many hours per signoff run (fill plus about 40 DRC parts). The job ceiling is 48 h, like P&R. The runner is serialized with synth and P&R as before.
- **Artifacts:** a filled GDS likely several hundred MB, plus reports. Retention is 30 days, like the other lanes.
