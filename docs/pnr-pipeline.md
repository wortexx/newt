# P&R pipeline reference

What actually runs, end to end, for the CI P&R lane (`docs/infra-plan.md`
Phase 5; `openspec/changes/ci-pnr-lane`). Two levels: the GitHub Actions
workflow that owns the VM and the artifacts, and the 10-stage OpenROAD flow
that workflow invokes on it.

## CI workflow level (`.github/workflows/pnr.yml`)

| Job | Runs on | What it does |
|---|---|---|
| `start` | `ubuntu-latest` | OIDC login to Azure, starts the self-hosted VM (idempotent — no-op if already running). |
| `restore-checkpoints` | self-hosted VM (no container) | Only does work when `PNR_RESUME_FROM_RUN` (repository variable) or the `resume_from_run` dispatch input names a previous run: downloads that run's checkpoints from Blob into `/home/newt/pnr-restore/<run_id>` — outside the workspace, which `actions/checkout` would `git clean -ffdx`. The `pnr` job's own restore step then honors the `resume_exclude` dispatch input to leave named checkpoints out, so their stages run again. Runs outside the job container because az CLI lives on the VM host, and design D8 gives the `pnr` job no Azure access. |
| `pnr` | self-hosted VM | Checks out the repo, generates the hardware config, pickles RTL, runs `make synth-all` (cached — see below) then `make -C target/ihp13/openroad -f openroad.mk run-pnr PROJ_NAME=basilisk` (the 10-stage flow below), then moves the stage checkpoints and `synth-key.txt` out of the workspace into `/home/newt/pnr-export/<run_id>` (the export step — see the collision note below), streams the final DEF to GDS when there is one (best-effort, see "GDS stream" below), builds a stage-status summary from `pnr_status.log`, uploads the final DEF, the GDS (`basilisk-pnr-gds`) and the reports/logs as workflow artifacts. |
| `upload-checkpoints` | self-hosted VM | Pushes `.zip` checkpoints from `/home/newt/pnr-export/<run_id>` — never from the workspace — to the `pnr-checkpoints` blob container (task 1.3) so a later run can resume without redoing synth+P&R from scratch, then removes that directory. Fails loudly when the `pnr` job succeeded but left no checkpoint to upload; a `pnr` job that failed before its first checkpoint, or never reached the export step, is reported and passed over. |
| `stop` | `ubuntu-latest` | Checks whether the runner is still needed (busy, or another `pnr.yml`/`synth.yml` run queued) before deallocating the VM — the coexistence guard. |

Triggers: `schedule`, `workflow_dispatch`, `push`; no `pull_request` (P&R is
too slow/expensive to run on every PR). `concurrency: group: pnr,
cancel-in-progress: false` prevents two `pnr.yml` runs from fighting over
the same VM. It says nothing about the workspace the two lanes share, and
neither does the `stop` guard — but the lanes' own automated runs can no
longer hurt each other there, because the `pnr` job hands its checkpoints to
`/home/newt/pnr-export/<run_id>` before it releases the runner, so a
`synth.yml` (or any other) checkout that lands between `pnr` and
`upload-checkpoints` has nothing of this run's to clean. Manual out-of-band
work on the same workspace is the remaining sharp edge (a real one — see the
Notes section).

`vm-watchdog.yml` runs hourly and deallocates the VM if it's sat idle,
independent of this workflow — the backstop for a `stop` job that never ran.

### Manual dispatch inputs

`workflow_dispatch` accepts seventeen optional inputs, all empty by default
(`resume_from_run`, `resume_exclude`, `stop_after`, `gpl_density`,
`gpl_keep_resize`, `die_scale`, `dpl_legalizer`, `dpl_max_displacement`,
`skip_grt_repair`, `drt_end_iter`, `antenna_repair`, `grt_metal2_adjust`,
`sram_metal5_adjust`, `sram_end_metal5_adjust`, `sram_end_sides`,
`pdn_repair_channels`,
`cell_pad_sites` — matching `pnr.yml`'s
`inputs:` keys exactly). With all of them empty, a dispatched run
behaves exactly like a scheduled run:

- `resume_from_run` — a previous run's ID whose checkpoints to restore
  before P&R starts (feeds `restore-checkpoints`, above). The `pnr` job's
  restore step refuses to resume if those checkpoints were built from a
  different netlist than the dispatched ref produces (the synth-key
  identity guard). That guard checks only the netlist. Change
  `adopt-drc-clean-defaults-and-requote` moved the flow's defaults (die
  scale 1.10 → 1.25, `gpl_density` 0.65 → 0.50, `grt_metal2_adjust`
  0.30 → 0.60, `sram_metal5_adjust` 0 → 0.55, `antenna_repair` skip →
  jumper, `drt_end_iter` 5 → 28), and a checkpoint does not record the
  values it was built with. So when resuming a run made before that change,
  set the old values explicitly (`die_scale=1.10`, `gpl_density=0.65`,
  `grt_metal2_adjust=0.30`, `sram_metal5_adjust=0`, `antenna_repair=skip`,
  `drt_end_iter=5`), or the stages that run again mix settings with the
  restored ones.
- `resume_exclude` — space-separated checkpoint base names (no project
  prefix, no `.zip`) to leave out of that restore, so their stages run
  again. Feeds `PNR_RESUME_EXCLUDE`. The names are the Checkpoint column of
  the stage table below, plus `ant_jumper` (the `ant` stage's intermediate
  result). A restored checkpoint always skips its stage, so excluding one
  stage means excluding every later one too, e.g.
  `grt_repaired ant_jumper ant drt final`.
- `stop_after` — a stage name (see the stage table below) after which the
  driver stops rather than continuing through `final`. Feeds
  `PNR_STOP_AFTER`. Does not change the gate (`PNR_GATE`, fixed at `grt`
  and not exposed as an input). A dispatch that stops before the gate
  exits 0 if every stage so far passed or was restored. Its last row in
  `pnr_status.log` reads `stop-after` (`stop-after from-checkpoint` when
  only restored checkpoints were needed), the job log has a `::notice::`,
  and the stage-status summary says **Stopped early**: the gate was not
  reached, so the run is not a full-flow result. A stage failure before
  the gate still exits non-zero (change `pass-deliberate-early-stops`).
- `gpl_density` — the global-placement starting target density for both
  `gpl` passes, e.g. `0.70`. Feeds `PNR_GPL_DENSITY`. Empty means
  `pnr_gpl_density`'s default in `scripts/pnr/common.tcl`, `0.65`, the
  upstream value (`0.50` while the die scale defaulted to 1.25).
- `gpl_keep_resize` — `gpl` pass 2's `-keep_resize_below_overflow`. Feeds
  `PNR_GPL_KEEP_RESIZE`. Empty means `pnr_gpl_keep_resize`'s default in
  `common.tcl` (0: the timing-driven iterations are virtual); `1.0` is
  OpenROAD's default and restores the flow before this setting.

- `die_scale` — the core's width and height relative to the taped-out
  Basilisk die. Feeds `PNR_DIE_SCALE`. Empty means `pnr_die_scale`'s default
  in `common.tcl`, `1.02`: a 6219 × 5452 µm die, inside the taped-out
  Basilisk's 6230 × 5478 µm. The public IO ring is 60 µm shallower per side,
  so `1.0`, the taped-out core, gives only 6110 × 5358 µm. This default
  legalizes (61.8 % after `cts`) but ends `grt` with an overflow of 363,919
  (run 51686152048), so it is not expected to route. With both SHA-3 arms, `1.0` could not be
  legalized after `cts`, `1.10` legalized but did not route, and `1.25` (core
  40.29 M µm², the default until 2026-12-25, with `gpl_density` 0.50) routed
  to 8 violations (run 39906592139). Compare runs only at the same setting. Changing it invalidates every checkpoint from
  `floorplan` on, so do not combine it with `resume_from_run`.

- `dpl_legalizer` — the legalizer every `detailed_placement` call uses
  (`dpl`, both `cts` passes, `grt_repair`). Feeds `PNR_DPL_LEGALIZER`. Empty
  means `pnr_dpl_legalizer`'s default in `common.tcl` (`diamond`, OpenROAD's
  classic legalizer, which places every cell or fails); `negotiation` is
  OpenROAD's own default, which left 10–13 k overlapping cells in every run
  before `use-diamond-legalizer`. Any other value fails the stage. Either way
  `dpl` and `cts` end with a gated legality check. Changing it invalidates
  the `dpl` checkpoint and everything after it, so with `resume_from_run`
  also exclude `dpl cts grt grt_repaired ant_jumper ant drt`.

- `dpl_max_displacement` — the legalizer's search window, passed to every
  `detailed_placement` call as `-max_displacement`, in microns: one value
  for both directions or `x y`. Feeds `PNR_DPL_MAX_DISPLACEMENT`. Empty means
  `pnr_dpl_max_displacement`'s default in `common.tcl`, `1000 1000`
  (±2083 sites, ±264 rows); `openroad` keeps OpenROAD's own window (±500
  sites, ±100 rows here), which left 3,719 cells unplaced in `cts` at 71.3 %
  utilization (run 38071835792). Each stage log's `DPL-0005` line records
  the window used. Like `dpl_legalizer`, it invalidates the checkpoints of
  every stage that legalizes.

- `skip_grt_repair` — whether to skip post-route timing repair. Feeds
  `PNR_SKIP_GRT_REPAIR`. Empty means `1`, the default on every scheduled and
  tag run: `grt_repair` only re-saves the `grt` checkpoint as
  `grt_repaired`. `0` runs `grt_repair.tcl`'s bounded repair (see the stage
  table). It stays best-effort either way: a failure or a timeout
  (`PNR_TIMEOUT_GRT_REPAIR`, 16h in `pnr.yml`) is logged in
  `pnr_status.log` and never changes the run's exit status.

- `drt_end_iter` — detailed routing's iteration budget,
  `detailed_route -droute_end_iter`. Feeds `PNR_DRT_END_ITER`. Empty means
  `28`, the budget on every scheduled and tag run: 29 iterations took
  7 h 04 m on run 39906592139 and ended at 8 violations (change
  `adopt-drc-clean-defaults-and-requote`; it was `5` before). `64` is
  OpenROAD's own default (change `drc-clean-pnr`). The stage's
  24h timeout (`PNR_TIMEOUT_DRT`) is fixed and still applies, and `drt`
  stays best-effort. Its `pnr_status.log` line records the budget used.

- `antenna_repair` — whether to run `repair_antennas` before detailed
  routing, and how. Feeds `PNR_SKIP_ANTENNA_REPAIR` and
  `PNR_ANTENNA_REPAIR_MODE`. Empty or `jumper` runs
  `repair_antennas -jumper_only`, as on every scheduled and tag run: it
  inserts no diode cells and so needs none of the legalization that stalled
  (change `drc-clean-sram-metal5-and-antenna`, design D2), and it took
  4 min on run 39906592139. `1` runs the full repair (jumpers and diodes),
  which hung at 101 % routing demand (run 34389061373) and again at 46 %
  utilization (run 39696194006). `skip` runs no repair, the default before
  change `adopt-drc-clean-defaults-and-requote`. Any other value fails the
  `start` job before the VM starts. The repair runs in its own stage,
  `ant`, with a 4 h timeout (`PNR_TIMEOUT_ANT`); if full repair fails or
  times out after its jumper step, `drt` routes the jumper result (change
  `finish-antenna-diode-repair`). Either way `ant` and `drt` stay
  best-effort, and `ant`'s `pnr_status.log` line says `antenna=full`,
  `antenna=jumper` or `antenna=skipped`.

- `grt_metal2_adjust` — the share of Metal2's capacity that global routing
  holds back (`set_global_routing_layer_adjustment Metal2`), in [0, 1).
  Feeds `PNR_GRT_METAL2_ADJUST`. Empty means `pnr_grt_metal2_adjust`'s
  default in `common.tcl`, `0.60` (`0.30`, chip.tcl's value, before change
  `adopt-drc-clean-defaults-and-requote`); Metal3 stays at 0.30. A larger
  value moves global routes off Metal2, which held 84 % of the
  detailed-routing violations on probe P2 (change `drc-clean-pnr`, design
  D7). Every routing stage logs `Global routing layer adjustment:` with the
  values used. It invalidates the `grt` checkpoint and everything after it,
  so with `resume_from_run` also exclude `grt grt_repaired ant_jumper ant drt`.

- `sram_metal5_adjust` — the share of Metal5's capacity that global
  routing holds back inside every SRAM's footprint
  (`set_global_routing_region_adjustment` on Metal5, one region per
  `RM_IHP*` instance), in [0, 1). Feeds `PNR_GRT_SRAM_METAL5_ADJUST`. Empty
  means `pnr_grt_sram_metal5_adjust`'s default in `common.tcl`, `0.55`
  (`0`, no hold-back, before change
  `adopt-drc-clean-defaults-and-requote`); `0` turns it off. The SRAMs' power-grid via stacks leave 8 rows of Metal5 pads
  over each macro, and only 43 % of the Metal5 tracks there clear them all.
  Run 39244019401's last 121 detailed-routing violations were wrong-way
  Metal5 jogs between those rows; at 0.55 run 39906592139 left 5 (change
  `drc-clean-sram-metal5-and-antenna`, design D1). Every routing stage logs
  `SRAM Metal5 adjustment: <v> over <n> regions`. No other layer's
  adjustment changes. Like `grt_metal2_adjust`, it invalidates `grt` and
  everything after it.

- `sram_end_metal5_adjust` — a further share of Metal5's capacity held
  back in a 40 µm strip (`pnr_sram_end_strip_um`) at the short ends of
  `RM_IHP*` instances that `sram_end_sides` chooses, in [0, 1). Feeds
  `PNR_GRT_SRAM_END_METAL5_ADJUST`. Empty means `0.5`; `0` adds no strip. The strips are added after the footprint
  regions, and region adjustments stack, so inside a strip at 0.55 and 0.5
  global routing keeps 0.45 × 0.5 = 22.5 % of Metal5. The router's last
  Metal5 shorts cross a middle-row SRAM 8–24 µm inside its east end (run
  41133143603; change `clear-sram-corner-router-shorts`, design D4). Every
  routing stage logs `SRAM-end Metal5 adjustment: <v> over <n> strips
  (40 um, <both|pin> end)`. The same resume rule as `sram_metal5_adjust`
  applies.

- `sram_end_sides` — which short ends get the `sram_end_metal5_adjust`
  strips. Feeds `PNR_GRT_SRAM_END_SIDES`. `both` puts one at both short
  ends of every SRAM: west and east for a macro wider than tall, south and
  north otherwise. `pin` (empty means `pin`) puts one only on
  each SRAM wider than tall, at the short end nearest the centre of its
  `A_DIN[0]` pin (west at R0, east at R180 for every SRAM master in the
  PDK), and none on SRAMs taller than wide, whose pin rows lie along a long
  edge. A wider-than-tall SRAM with no `A_DIN[0]` pin fails the stage. Any
  other value fails the first stage that runs, naming the variable. In run
  43937159728 the both-ends strips at the R90 I-cache macros' ends grew a
  short group from 1 to 6 markers (change `clear-remaining-router-markers`,
  design D1). With both settings at their defaults, run 45365266924 ended
  detailed routing with no markers (design D6). The same resume rule as
  `sram_metal5_adjust` applies.

- `pdn_repair_channels` — `0` removes the power-grid generator's
  channel-repair straps after `pdngen`, behind a before/after connectivity
  check; see the `floorplan` row of the stage table. Feeds
  `PNR_PDN_REPAIR_CHANNELS`. Empty means `0`, remove them (run 45262070315
  cleared their 7 shorts; VSS worst IR drop 1.3 → 4.9 mV); `1` keeps them,
  as `chip.tcl` always does. It acts only when
  `floorplan` runs, so a run resumed past `floorplan` keeps the restored
  grid, whatever the input says.

- `cell_pad_sites` — free sites kept on each side of every standard cell.
  Feeds `PNR_CELL_PAD_SITES`. Empty means `pnr_cell_pad_sites`'s default in
  `common.tcl`, `0`, no padding. Both `gpl` passes plan for it
  (`-pad_left/-pad_right`), and every `detailed_placement` call (`dpl`,
  `cts`, `grt_repair`) keeps it (`set_placement_padding -global`), so the
  gated legality checks after `dpl` and `cts` also fail on padding
  violations. `final` clears the padding before filler placement.
  **Not usable on this design yet** (change `drc-clean-pnr`): with one
  site, `cts` could not legalize its inserted buffers (25 of 983,276 cells,
  `DPL-0036`, run 39031099535). A fallback that re-legalized without
  padding was tried and reverted, because the failed padded attempt had
  already moved cells far: HPWL went from 110 M to 164 M µm, and detailed
  routing saw 9.56 M violations (run 39058290679). Each stage logs
  `Cell padding: <n> sites`. Meant to free Metal2 tracks for pin access
  (change `drc-clean-pnr`, design D8). One site adds about 22 % to the cell
  area. It invalidates the `gpl2` checkpoint and everything after it.

  The `gpl_*` inputs let a placement experiment run without a commit.
  Combined with `resume_from_run`, exclude `gpl` and every later checkpoint,
  or the restored placement is reused and the value has no effect.

Worked example — re-running just `grt_repair` against a previous full run's
checkpoints, stopping once it completes (design D1's "Run B"):

```console
$ gh workflow run pnr.yml \
    -f resume_from_run=<A> \
    -f resume_exclude=grt_repaired \
    -f stop_after=grt_repair
```

This restores run `<A>`'s checkpoints, skips every stage through `grt`
(all restored), excludes `grt_repaired` from the restore so `grt_repair`
itself runs again, and stops there — exercising one slice of the flow
against real data in minutes instead of the full ~26h run. With the
default `skip_grt_repair`, that slice only re-saves the checkpoint. To
measure the repair itself (change `bounded-grt-repair-measurement`), add
`-f skip_grt_repair=0`. The stage then takes hours, not minutes, up to its
16h timeout:

```console
$ gh workflow run pnr.yml --ref <branch whose netlist matches run A> \
    -f resume_from_run=<A> \
    -f resume_exclude=grt_repaired \
    -f stop_after=grt_repair \
    -f skip_grt_repair=0
```

## OpenROAD stage level (`target/ihp13/openroad/scripts/pnr/*.tcl`)

Architecture: one `openroad -exit` process per stage (not one long-lived
session like the original `chip.tcl`), driven by `run_pnr.sh`. Each stage
loads the previous stage's checkpoint (`save_checkpoint`/`load_checkpoint`,
a `.zip` of the physical database + netlist), does its work, and saves its
own checkpoint. This is what makes a mid-flow crash retryable (only the
dead stage reruns, not the whole flow) and a stopped run resumable (already-
checkpointed stages skip on restart). The cost: checkpoints don't carry SDC
constraints, dont-touch/dont-use sets, or routing-layer config — every stage
has to re-derive those itself via `common.tcl`'s `pnr_*` helper procs before
doing anything else.

| # | Stage | Checkpoint | Gate? | What it does |
|---|---|---|---|---|
| 1 | `floorplan` | `power_grid` | **Gate** | Reads the synthesized netlist, links the design, reads SDC, runs `check_setup`/`report_checks` sanity checks, creates the floorplan (ring layout, 2-way or 4-way L1 cache depending on `L1CACHE_WAYS`; core scaled by `pnr_die_scale`, default 1.02, see `die_scale` above; since change `public-io-ring` the core is the invariant: the earlier flow's site-snapped core, moved toward the origin by whole sites and rows, so 6,837.6 × 5,893.02 µm and 1,559 rows on the 4-way floorplan, and the die is that core plus 250 µm of pad ring (180 µm `sg13g2_io` cell + 70 µm bondpad) and the power-ring band on each side: 7,478 × 6,538 µm at 1.25, 120 µm less per axis than before; the log has `Die: …` and `Core: … (<sites> sites x <rows> rows …)`. `src/basilisk_io.tcl` then places the 148 pads at the earlier positions minus 60 µm along each edge (each keeps its place relative to the core), corners, IO fillers and one `bondpad_70x70` per pad outside the IO cell, with the IO terminals on the bondpads; it puts the pads' supply pins on `VDD`/`VSS`/`VDDIO`/`VSSIO` before `connect_by_abutment`, so the pad ring's rails join those nets), then blocks placement in every gap between a macro and the core edge no wider than `pnr_macro_margin_max` (`scripts/pnr/common.tcl`, default 20 µm; `PNR_MACRO_MARGIN_MAX`, `0` turns it off). The floorplan keeps macros 8 µm (east/west) or 14 µm (south/north) off the core edge, and without the blocking the placer filled those margins with logic the macros wall in (6,308 cells and 9,313 nets routed outside the core in run 38094932339; change `keep-cells-out-of-macro-margins`). The log lists every blockage (`Macro margin blocked: …`) and the total. Before that, it places the two Hyperbus delay lines (`delay_line_D4_O1_6P000`) on the rows' site grid as well as the double-row grid: their x is rounded up from `floor_leftX` (388.32 µm on today's floorplan, not 388.16). The macro abuts standard cells like a multi-row cell, and 0.16 µm off the grid its tie contacts and Activ clash with the neighbouring cells', which fails the foundry deck's `Cnt.a`, `Cnt.b` and `Act.b`. The log has `Delay line <inst> at x <x> y <y> um` for each instance and `Delay lines on the site grid: <n>`. The stage fails with `Delay line <inst> at … is off the standard-cell grid` if one is off the site or row grid (`check_delay_lines_on_grid` in `scripts/floorplan_util.tcl`, change `snap-delay-lines-and-fill-tm1-gaps`). Then it builds the power grid (stripes/rings). Right after `pdngen`, `pdn_check_core_pads` (`scripts/pdn_pad_connections.tcl`) fails the stage unless all core supply pads have their `vdd`/`vss` pins on `VDD`/`VSS`, every pad-ring IO supply pin is on `VDDIO`/`VSSIO`, and each of `VDD`/`VSS` has core-ring straps into the pad ring; it logs `Core ring straps into the pad ring <net>: <n> (west …, east …, south …, north …)`. The ring does not use `pdngen -connect_to_pads`: its pad straps make `pdngen` trim the core grid's TopMetal2 stripes short of the ring, and the channel-repair removal below then took the stripes for repairs (run 46724299360). The pad straps are drawn first instead, by `pdn_strap_ns_pads` and `pdn_strap_side_pads`. North and south: every 80 µm pad cell gets a TopMetal2 strap per net from its `vdd`/`vss` TopMetal1 rail to that net's TopMetal1 ring segment, with a `TopVia2EWNS` array at each end, split around the other net's core stripes. Each new via array also gets one TopMetal1 box over its cuts' enclosures, so the gap fill below does not count the sub-1.64 µm gaps between neighbouring enclosures (35,694 of them without it). West and east: a TopMetal2 strap from each `sg13g2_IOPadVdd`'s TopMetal2 `vdd` pin to the VDD ring, and TopMetal1 strips plus `TopVia2EWNS` arrays from each `sg13g2_IOPadVss`'s `vss` rail to the VSS ring, cut between `pdngen`'s VDD via pads under the VDD ring. They log `North/south pad straps: …` and `West/east pad straps: …`, and fail the stage if a strap would overlap another net's special wiring or ends without a via (change `public-io-ring`, design D5). Right after `pdngen` it connects the two Hyperbus delay lines (`delay_line_D4_O1_6P000`). They take power only on Metal1 rails, which pdngen leaves 0.44 µm short of the core rails on both sides. So it adds a Metal1 box over each gap, abutting the pin rail (`scripts/pdn_delay_line_rails.tcl`), and logs `Delay-line rail bridges: <n>` (48 on today's floorplan). The stage fails if a delay-line supply rail has no same-net rail within 1 µm on either side, or if the macro is not placed R0 (change `fix-delay-line-power-rails`). pdngen always adds channel-repair straps: TopMetal2 straps inside the core's y-range and shorter than the core, 10 on the floorplan before `public-io-ring`, whose via stacks are the pads behind two of the router's shorts. The log records `PDN channel repair: on|off` and `PDN TopMetal2 straps shorter than the core: <n>`. `PNR_PDN_REPAIR_CHANNELS` (`scripts/pnr/common.tcl`, default 0; `1` keeps them) removes them, with every via stack under them (`scripts/pdn_repair_straps.tcl`), logging `PDN channel-repair straps removed: <n> (<m> shapes under them)`. It is gated: `check_power_grid -dont_require_terminals` runs on VDD and VSS before and after the removal, the reports go to `basilisk_pgcheck_<net>_{before,after}.rpt`, and the stage fails before saving `power_grid` if the after-check reports anything the before-check did not. The log then has `Power grid check <net>: ok (<k> pre-existing)` or `failed`, followed by the new reports. With the delay-line bridges in place, the before-check reports nothing. The setting acts only when `floorplan` runs (change `clear-sram-corner-router-shorts`; default 0 since `clear-remaining-router-markers`). `chip.tcl` does not set it and keeps the straps. Next it fills every gap between two same-net TopMetal1 supply shapes that is narrower than the layer's spacing (1.64 µm). pdngen leaves such gaps between the core grid's and the SRAM macro grid's via pads over the stacked SRAM columns, and they fail the deck's `TM1.b` (`scripts/pdn_fill_gaps.tcl`). The log has `Same-net TopMetal1 gaps filled: <n>` (12 on today's floorplan). The stage fails with `TopMetal1 gap fill on <net> would touch <other> at x … y … um` if a fill would touch the other supply net. Last, on every run, the same check runs once more on the final grid (`basilisk_pgcheck_<net>_final.rpt`). The log has `Power grid check <net>: clean`, or `failed (<n> reports)` followed by each report, and any report fails the stage before it saves `power_grid`. A run resumed past `floorplan` keeps its checkpoint's grid. Checkpoints made before this check exist still have the delay lines unpowered. Only stage that reads the netlist directly — everything after loads a checkpoint. Changing `PNR_MACRO_MARGIN_MAX`, or resuming a run with this blocking from checkpoints made before it, mixes floorplans: the restore's synth-key guard does not catch it, because the netlist is the same, so do not combine either with `resume_from_run` across that boundary. |
| 2 | `pre_place` | `pre_place` | **Gate** | Repairs tie-cell fanout, then `remove_buffers`. Deliberately its own tiny stage: `remove_buffers` is known to segfault roughly 1 run in 3, and isolating it means a retry only redoes this cheap step, not floorplan/power-grid. The only stage with a configured retry (1). |
| 3 | `gpl` | `gpl2` | **Gate** | Global placement, two passes. Pass 1 (routability-driven) gives rough parasitics; `repair_design`/`repair_timing -repair_tns 70` clean up setup violations on that rough placement; pass 2 (routability + timing-driven) is the placement that actually carries forward. Both passes start from target density `pnr_gpl_density` (`scripts/pnr/common.tcl`, default 0.50; `PNR_GPL_DENSITY` / the `gpl_density` input override it). Pass 2's timing-driven iterations are virtual (`-keep_resize_below_overflow`, `pnr_gpl_keep_resize`, default 0; `PNR_GPL_KEEP_RESIZE` / the `gpl_keep_resize` input): they re-weight nets but insert no buffers. `gpl.tcl` logs both values. Both passes run routability mode with `-routability_inflation_ratio_coef 2.5 -routability_max_inflation_ratio 2.5`, so cells in congested regions are inflated enough to move; upstream's 1.2 added about 1 % area per routability iteration, and with the macro margins blocked it let the displaced cells pile into the SPI host corner and tripled `grt` overflow (change `keep-cells-out-of-macro-margins`, runs 38254112819 and 38395368038). Only stage besides `drt` that calls `set_thread_count` (up to 32 threads, capped by the VM's core count). |
| 4 | `dpl` | `dpl` | **Gate** | First `repair_design` on the final global placement: it buffers or resizes gates that overload their nets, with a slew and capacitance margin of `pnr_dpl_repair_margin` percent (`scripts/pnr/common.tcl`, default 20; `PNR_DPL_REPAIR_MARGIN` overrides it, `off` skips the repair). `gpl`'s own repair runs before its second pass moves the cells, so it does not cover them. Then detailed (legalized) placement + mirror optimization. Single-threaded. Legalizes with `pnr_dpl_legalizer` (`scripts/pnr/common.tcl`, default `diamond`, OpenROAD's classic legalizer; `PNR_DPL_LEGALIZER=negotiation` selects OpenROAD's default, which leaves cells overlapping on this design). Ends with a **gated** `check_placement`: any overlap, padding or blocked-layer violation fails the stage before its checkpoint is saved, with the counts in `pnr_status.log` and the markers in `basilisk_dpl_check_placement.rpt`. Afterwards `run_pnr.sh` reports how `gpl` ended (below). |
| 5 | `cts` | `cts` | **Gate** | Clock tree synthesis. Lifts clock dont-touch (only stage that does — clock nets are protected everywhere else), repairs clock inverters and post-CTS wire length, legalizes, then `repair_timing -setup -repair_tns 90` to fix the setup violations CTS itself introduces. Both legalizations use the same legalizer as `dpl`, and the stage ends with the same **gated** `check_placement` (`basilisk_cts_check_placement.rpt`). Until `use-diamond-legalizer` this check was caught and non-fatal, and 10–13 k overlapping cells reached `grt` in every run, until `drt` aborted on them (`DRT-0218`, run 37996272102). Right after `clock_tree_synthesis`, `pnr_report_clock_trees` logs `Clock tree <net>: depth=<d> buffers=<n> fanout_le2=<m> span_um=<s>` for every tree it built and appends the same as `cts-tree <net> …` lines to `pnr_status.log` (change `stabilize-cts-tree-depth`). `depth` is the H-tree's level count, `buffers` counts root, H-tree and leaf buffers, `fanout_le2` the buffers driving one or two loads, and `span_um` the widest x-plus-y extent of the loads of one deepest-level buffer. A register tree (`clk_i_regs`) two levels deeper than the reference run, with thousands more at `fanout_le2`, is the CTS stop-rule flip of run 44708127322 (depth 13 against 11, 20,527 against 14,380 buffers, +0.3 W clock power). The span shows branches with far-apart sinks, but it is not the stop rule's own margin. The report never fails the stage: a failure in it is logged as a warning, and the build is then kept. **Rebuild.** The register tree, the tree with the most buffers, is *deep* when more than 10 % of its buffers drive one or two loads (`pnr_cts_choose_build`). The probe of 2026-11-22 measured 0.3–0.7 % in shallow trees and 18–40 % in deep ones. Each build logs `CTS build <n>: clock_tree_synthesis …` with its full command line, then `CTS build <n>: exponent=<e> net=<net> depth=<d> buffers=<b> fanout_le2=<m> deep=<0|1>`, and appends the same as a `cts-build <n> …` line to `pnr_status.log`. If build 1 is deep, the stage writes its count to `cts_build1.txt` in the save directory and exits 75 before anything is saved. `run_pnr.sh` logs `cts rebuild build=2` and reruns the stage from `dpl` with `PNR_CTS_BUILD=2`, which builds with `-clustering_exponent` `PNR_CTS_REBUILD_EXPONENT` (default 3). Build 2 is kept unless it is deep with more near-empty buffers than build 1. In that case build 3 repeats build 1's options, which gives the same tree because CTS is deterministic, and is kept. The kept build logs `CTS build <n> kept` and `cts-kept build=<n>`. A rebuild does not use the stage's retry budget, and `pnr_cts.log` holds only the last build; the `.timestamped` log has all of them. On run 44382400639's placement build 1 is kept (11 levels). On 44708127322's, build 1 is deep (13 levels) and build 2 gives 11 levels with 14,383 buffers. No single setting gave the same depth on both without costing clock power (change `stabilize-cts-tree-depth`, task 2.2). `PNR_CTS_CLUSTERING_EXPONENT` sets build 1's exponent (empty: OpenROAD's default, 4) and turns the rebuild off. `PNR_CTS_REBUILD_EXPONENT=off` turns the rebuild off as well. An invalid value fails the stage with a message naming the variable. `PNR_CTS_BUILD` is set by the driver only. |
| 6 | `grt` | `grt` | **Gate — the actual gate** (`PNR_GATE` default) | Global route: `global_route -congestion_iterations 14 -allow_congestion -verbose`. `PNR_GRT_CRITICAL_NETS` (dispatch input `grt_critical_nets`) adds `-critical_nets_percentage`, giving the worst-slack nets priority in the congestion iterations; unset by default, which is OpenROAD's 10. `PNR_GRT_RESISTANCE_AWARE` (`grt_resistance_aware`, a percentage) adds `-resistance_aware -res_aware_nets_percentage <n>`; off by default. This is the stage the whole flow is judged on — `run_pnr.sh` exits non-zero if this fails, regardless of the best-effort stages after it. The long pole by far: single-threaded, congestion-bound at ~63–65% utilization. `-congestion_iterations` was cut from `chip.tcl`'s original 80, to 20, to 14 across three real timeout failures — the last cut wasn't about average per-iteration cost but a specific finding: iterations 1–14 complete trivially, then iteration 15 itself triggers a clock-net NDR-relaxation cascade with no observed sign of ever terminating (10+ hours, no completion). See Notes. |
| 7 | `grt_repair` | `grt_repaired` | Best-effort | Post-route timing repair using global-route-based parasitics: buffer insertion, incremental global route, `repair_timing -repair_tns 20 -max_buffer_percent 15` (bounded down from chip.tcl's original 100 — that looped effectively forever on this design). `PNR_SKIP_GRT_REPAIR=1` skips the work but still re-saves the checkpoint under the uniform name `ant.tcl` expects. **Skipped by default in `pnr.yml`** (the `skip_grt_repair` input, empty = skip; `0` runs it) — even with its `global_route` calls bounded the same way `grt.tcl`'s are, real data (`pnr-bringup-6`, and again run `37512872714` on the post-2026-10-03 placement, where the incremental re-route after `repair_design` fell into the `GRT-0273` NDR-relaxation cascade; `docs/infra-plan.md` Phase 11) shows it still doesn't converge within 16h (see Notes); skipping lets `drt`/`final` actually run and produce a DEF while grt_repair's own timeout/tuning is revisited separately. |
| 8 | `ant` | `ant` (and `ant_jumper`) | Best-effort | Antenna repair on the global routes, in its own process so its timeout bounds it (change `finish-antenna-diode-repair`). `PNR_ANTENNA_REPAIR_MODE=jumper` (the default) runs `repair_antennas -jumper_only` and saves `ant_jumper`, then the same design as `ant`. `full` runs the same jumper step and saves `ant_jumper`, then one incremental `pnr_detailed_placement` call on the already-legal design, which makes the legalization inside `repair_antennas -diode_only` use the flow's legalizer (diamond by default; OpenROAD's legalizer choice is sticky within a process), then the diode step, `repair_antennas -diode_only -allow_congestion`, and saves `ant`. The flag makes the diode step's incremental global reroute accept the overflow the global route already has, as `grt.tcl` and `grt_repair.tcl` do; without it the reroute tries to clear all overflow (up to 31 rip-up rounds, then `GRT-0232`), and hung run 40399844770 for 3 h 52 m (change `allow-congestion-in-diode-repair`). The stage logs `Diode reroute: congestion allowed`, turns on `grt::set_verbose` so the reroute logs `GRT-0009 rerouting <n> nets`, and logs `Diode step: <s> s (congestion allowed)` when the step returns. The jumper call takes no flag: with FastRoute it does no reroute. `PNR_SKIP_ANTENNA_REPAIR=1` saves the design unchanged as `ant`. If the stage fails or times out after saving `ant_jumper`, `run_pnr.sh` logs `ant failed exit=<rc> attempts=<n> fallback=ant_jumper` and still runs `drt`; without `ant_jumper` the usual predecessor-failed rule applies. Full repair inside `drt` hung twice (runs 34389061373 and 39696194006), which is why it has its own stage. 4 h timeout. |
| 9 | `drt` | `drt` | Best-effort | Loads `ant`, or `ant_jumper` when `ant` has no checkpoint, and records which in its status line (`input=ant` or `input=ant_jumper`). Bridges wrong-direction route guides first (`pnr_bridge_wrong_way_guides`, `PNR_BRIDGE_GUIDES=0` turns it off): every guide spanning more than one gcell against its layer's preferred direction is copied onto the adjacent preferred-direction layer, since detailed routing cannot traverse it and aborts with `DRT-0218` otherwise (change `bridge-wrong-way-route-guides`). Bridging runs after `ant`, so it sees the guides antenna repair rewrote. Then detailed routing (`detailed_route`, multi-threaded like `gpl`), then `check_antennas` on the routed design (see **Antenna violations** below). `-droute_end_iter` (default 40, override via `PNR_DRT_END_ITER`; the lane uses 28) bounds the iteration budget, so the stage ends inside its 24 h timeout and keeps its checkpoint. On the 1.25 die with the routing hold-backs, 29 iterations took 7 h 04 m and converged to 8 violations (run 39906592139); on the earlier 1.10 die each iteration took about 3 h and violations barely fell (3.12 M → 2.64 M → 2.58 M, run 38178131540). |
| 10 | `final` | `final` | Best-effort | Applies the checked-in route patches in `src/<proj>_route_patches.tcl` (`scripts/pnr/route_patch.tcl`): exact segment/via edits per net, each a single router shape that `detailed_route` accepts but minimal DRC flags. A net is patched only if every edit matches exactly once; the log has `Route patch: <net>: applied <n> edit(s)`, or a `WARNING: route patch: <net> skipped, …` when the routing changed under it (the patches are tied to one drt result, and minimal DRC then decides). Then filler cell placement, a non-fatal `check_placement`, and `out/<proj>.final.def`, the artifact the workflow uploads. After the DEF it writes the post-route timing report `<proj>.final.timing.rpt` (`scripts/pnr/final_timing.tcl`, change `refocus-on-fabricable-chip`): it re-applies `src/basilisk_postcts.sdc` (propagated clocks; `pnr_load` reads only `basilisk.sdc`, so the earlier stages' reports use ideal clocks), extracts parasitics with OpenRCX. The rules file, `rcx/IHP_rcx_patterns.rules`, is fetched by `make rcx-rules`, which `run-pnr` runs first: OpenROAD-flow-scripts' `ihp-sg13g2` platform at a pinned commit, checked by SHA-256 (`scripts/fetch_rcx_rules.sh`, `RCX_RULES_*` in `openroad.mk`). It is not committed, because that platform carries no licence file of its own, and a failed fetch leaves `final-timing not-computed rules-missing`. Extraction runs after the DEF and the checkpoint, because it removes metal patches from the database (croc's `05_finishing.tcl` warns of the same), and reports setup at the `slow` corner and hold at `ff`: WNS and TNS per corner, then the worst slack and full path per path group. This stage alone loads the tech with `pnr_signoff_corners` set, which adds the `slow` corner (stdcell and SRAM `slow_1p08V_125C`, delay line `max.lib`, `sg13g2_io` typical for want of a slow view, logged); every other stage keeps `tt ff`, so no repair changes. Its status row is `final-timing ok setup_slow_wns=… setup_slow_tns=… hold_ff_wns=… hold_ff_tns=…`, or `final-timing not-computed <reason>` with no figures (missing rules, failed extraction or report). A report failure never costs the DEF. |

**Gate vs. best-effort**: stages 1–6 (`floorplan` through `grt`) must all
succeed for `run_pnr.sh` to exit 0; `PNR_GATE` controls exactly where that
line is (default `grt`, per `specs/pnr-flow`: "success is gated through
global route"). Stages 7–10 run regardless and record their outcome in
`pnr_status.log`, but never flip the overall exit code — a bad
`grt_repair`/`ant`/`drt`/`final` doesn't fail CI. This matches the project's
accepted reality that clean routing on this design is a stretch goal, not a
requirement.

**Placement report** (`run_pnr.sh`, after `dpl`, whether `dpl` passed or
not). One line with what decides `dpl`'s legalization time: whether `gpl`'s
pass 2 reverted after a divergence (`GPL-0999`) and at what overflow; the
final placement-area inflation (`GPL-1014`); `dpl`'s utilization
(`DPL-0009`); the legalizer that ran (the `Legalizer:` line
`pnr_detailed_placement` logs); `dpl`'s legality check (passed, failed with
its violation counts, or no result when `dpl` did not finish); and, for the
negotiation legalizer, the illegal cells it starts from (its iteration-0 row;
the diamond legalizer logs no such count). `dpl` prints utilization,
legalizer and iteration-0 row before it legalizes, so they are there even
when the stage times out. When `gpl` was restored from a checkpoint, the `gpl` fields are left out and the `dpl` fields are still reported. A pass-2 revert emits a `::warning::`.
The report never changes the exit status (`specs/pnr-flow`). Why it exists:
in every run on record, pass 2 reverted at overflow ≈ 0.19–0.22, and `dpl`
started from 83 k to 223 k illegal cells, which timed it out at its old 2 h
limit (`docs/infra-plan.md` Phase 11).

The same line ends with two counts of cells that macros wall in, from
`dpl.tcl`'s `Macro margins:` and `Macro channels:` log lines (change
`keep-cells-out-of-macro-margins`): `macro margins: <n> cells (gap <= 20 um)`
and `macro channels: <n> cells (gap <= 40 um)`. The first counts cells
between a macro and the core edge, which the floorplan blocks, so it should
be 0; a non-zero count raises a `::warning::`. The second counts cells in
channels between two facing macros (`PNR_MACRO_CHANNEL_MAX`, default 40 µm).
The floorplan blocks these too (`block_macro_channels`, `0` turns it off), so
it should also be 0 and warns otherwise. Until 2026-12-28 they kept their
rows: at die scale 1.15 the cells and clock buffers between the bottom-left
cache SRAMs had to cross the upper SRAM on Metal5, and 65 % of the `grt`
overflow sat there (run 52034618586). Either is `not reported` when
`dpl` did not get that far. Both are logged before `dpl`'s legality check,
so a failed check still has them.

**Routes outside the core** (`run_pnr.sh`, after `grt`). One line,
`Nets routed outside the core: <n>`: the nets with at least one route-guide
rectangle whose centre lies outside the core area, counted from
`basilisk_route.guide` with the core area `grt.tcl` logs. Nets walled in
behind macros escape through the band between the core and the pads, which
has almost no routing capacity; run 38094932339 had 9,313 of them. It reads
only what the current `grt` run logged (`Route guides written:`), prints
`not computed (<reason>)` otherwise, takes about 15 s, and never changes the
exit status.

**Antenna repair** (`run_pnr.sh`, after `ant`, whatever its outcome;
change `finish-antenna-diode-repair`, design D3). `report_ant_outcome`
reads `pnr_ant.log.timestamped` (the copy that keeps its tail when a
timeout kills the stage) and writes one `pnr_status.log` line,
`ant-repair jumpers=<n> diodes=<m> legalizer=<l> left=<k>`: jumpers from
`GRT-0302`, diodes from `GRT-0015`, the diode step's legalizer
(`negotiation` if `DPL-1102` appears after the stage's `Antenna repair:
diodes` line, `diamond` otherwise, `none` without a diode step) and the
legalization violations left (the last `DPL-0701`, 0 without one). It
writes `ant-repair none` when the stage logged no repair (skip, or a
failure before the jumper step), and raises a `::warning::` when `ant`
selected diamond but `DPL-1102` shows negotiation ran. When the stage
reached the diode step, the line also carries `rerouted=<r> diode_s=<s>`
(change `allow-congestion-in-diode-repair`, design D2): the net count of
the last `GRT-0009` after the marker, and the seconds from the stage's
`Diode step:` line. Either is empty when its line is missing, so
`diode_s=` with nothing after it means the stage was killed during the
diode step. A `GRT-0232` after the marker raises a `::warning::`, since
with `-allow_congestion` the reroute should never raise it. The step
summary shows the row. It never changes the exit status.

**Detailed-route violations** (`run_pnr.sh`, after `drt`, whatever its
outcome; change `drc-clean-pnr`). The router's own counts from
`pnr_drt.log`: every `DRT-0199 Number of violations = N` line (one per
iteration) and the `Viol/Layer` table after the last one (the final
iteration by type and layer). They go to `reports/basilisk.drt.violations.txt`
and to one `pnr_status.log` line,
`drt-violations final=<N> iterations=<k> trajectory=<n0,n1,…>`, or
`drt-violations none` when the router logged no count; the step summary
shows both. Never the DRC report file's entries: OpenROAD caps
`basilisk_route_drc.rpt` at 10,000 markers per violation type, so run
38473439796 listed 21,110 entries where the router counted 715,558. The
report never changes the exit status.

**Antenna violations** (`drt.tcl` and `run_pnr.sh`, after `drt`; change
`drc-clean-sram-metal5-and-antenna`, design D3). After `detailed_route`
and before its checkpoint, `drt.tcl` runs `check_antennas` on the routed
design, whether or not antenna repair ran, and whichever of `ant` and
`ant_jumper` it routed. The full listing goes to
`reports/basilisk_antenna.rpt`, which was 103 MB on run 39244019401. The
check runs inside its own `catch`, so a failing check is logged and `drt`
still ends `ok`. `run_pnr.sh`'s `report_antenna_outcome` then reads the
checker's own counts from `pnr_drt.log` (the last `ANT-0002 Found N net
violations` and `ANT-0001 Found M pin violations`) and writes one
`pnr_status.log` line, `drt-antenna nets=<N> pins=<M>`. It writes
`drt-antenna none` instead when `drt` saved no routed design or the
checker logged no count, and never writes a zero in that case. The step
summary shows the row and names the report. The check adds a few minutes
to `drt` and never changes the exit status.

**Per-stage timeouts** (`run_pnr.sh`, override via `PNR_TIMEOUT_<STAGE>` or
blanket `PNR_STAGE_TIMEOUT`): `floorplan` 1h, `pre_place` 30m, `gpl` 4h,
`dpl` 4h, `cts` 8h, `grt` 4h (in practice needed 8h+ — see Notes),
`grt_repair` 6h, `ant` 4h (also 4h in `pnr.yml`, `PNR_TIMEOUT_ANT`), `drt` 16h (24h in `pnr.yml`, `PNR_TIMEOUT_DRT`, as margin over the
lane's 28-iteration budget, which took 7 h 28 m of `drt` on run 39906592139), `final` 4h (raised from 1h for the post-route extraction and timing report).

## Pad ring and board pulls (`target/ihp13/src/mc_pad.sv`)

The pad ring is built from IHP's public IO library `sg13g2_io`. Its LEF,
Liberty and Verilog are committed under `target/ihp13/pdk/sg13g2_io/`, taken
from IHP-Open-PDK `e73adb40`, the KLayout-tech pin; `make drc-tech` fetches the
GDS (change `public-io-ring`). Each pad is still one of the `mc_pad_*`
wrappers that `hw/iguana_chip.sv` instantiates as `pad_<name>`, with the cell
as `pad_<name>.i_pad`:

| Wrapper | Cell | Pins | Count |
| --- | --- | --- | ---: |
| `mc_pad_in` | `sg13g2_IOPadIn` | `pad`, `p2c` | 7 |
| `mc_pad_io` | `sg13g2_IOPadInOut16mA` | `pad`, `c2p`, `c2p_en` (active-high), `p2c` | 61 |
| `mc_pad_vddco` / `mc_pad_gndco` | `sg13g2_IOPadVdd` / `sg13g2_IOPadVss` | core supply | 24 / 24 |
| `mc_pad_vddio` / `mc_pad_gndio` | `sg13g2_IOPadIOVdd` / `sg13g2_IOPadIOVss` | IO supply | 16 / 16 |

Corners are `sg13g2_Corner`, the gaps are filled with `sg13g2_Filler*`, and
every pad has a `bondpad_70x70` (from croc, `target/ihp13/pdk/bondpad/`)
outside it at the die edge.

**Board pulls.** `sg13g2_io` has no pull-up or pull-down pads. The
pre-release library had them (`ixc013_b16mpup`/`ixc013_b16mpdn`), and these
pins relied on them. A board must pull them instead:

| Pin | Pull | Why |
| --- | --- | --- |
| `rst_ni` | up | reset inactive when undriven |
| `boot_mode_0_i`, `boot_mode_1_i` | down | boot mode 0 (preload) by default |
| `jtag_tck_i`, `jtag_tms_i`, `jtag_tdi_i` | down | JTAG idle |
| `jtag_trst_ni` | up | JTAG not in reset |
| `jtag_tdo_o` | down | defined level while TDO is not driven |
| `uart_tx_o`, `uart_rx_i` | up | UART idle (mark) level |
| `i2c_sda_io`, `i2c_scl_io` | up | I2C open-drain bus |
| `spih_csb_0_o`, `spih_csb_1_o` | up | SPI chip selects inactive |
| `usb_clk_i` | down | no USB clock |

Each of these pads has a `// board pull-up` or `// board pull-down` comment in
`iguana_chip.sv`, and the Questa fixture (`target/sim/src/fixture_iguana.sv`)
models the same pulls as board components.

## GDS stream (`target/ihp13/klayout/`)

After the flow, the routed DEF is streamed to GDS with KLayout
(`docs/infra-plan.md` Phase 19 Stage A; change `stream-final-gds`). This is
a separate step, not a `run_pnr.sh` stage: it is not OpenROAD, saves no
checkpoint, and runs on any DEF.

```bash
make gds                                    # target/ihp13/openroad/out/basilisk.final.def
make gds GDS_DEF=/path/to/basilisk.final.def   # e.g. a downloaded basilisk-pnr-def artifact
```

Outputs, in `target/ihp13/klayout/out/`: `basilisk.gds.gz` (top cell
`iguana_chip`) and `basilisk.stream.log`. The lane runs the same thing as its
"Stream GDS" step after P&R when a DEF exists, and uploads both as the
`basilisk-pnr-gds` artifact. A failed stream is reported in the run summary
and never fails the run.

- **Inputs** (`klayout.mk`): the LEFs P&R reads (`init_tech.tcl`, including
  the delay line's `.abst.lef`, the `sg13g2_io` LEF and the bondpad LEF), the
  GDS of the standard cells, the delay line, all six SRAM sizes, the IO
  library and the bondpad, and the layer map `src/sg13g2.map` (IHP drawing
  layers; top-level pin names as text on `<Metal>.txt`, n/25).
  `scripts/def2stream.py` takes them as `-rd` variables, as croc's does. The
  IO library's GDS (71 MB) is not in git: `make gds` first runs `make
  drc-tech`, which fetches it at the KLayout-tech pin and checks the committed
  IO views against it (change `public-io-ring`).
- **Cells.** Every LEF cell is emptied and refilled from its GDS. Each merged
  GDS keeps its own top cells' names, so they bind to the DEF's instances, and
  every other cell in it becomes `G<k>_<name>` (k = position in the GDS
  list). Without that rename, the delay line's `VIA_Via1_YX_so` replaces the
  DEF's via of the same name, and the SRAM sizes overwrite each other's
  `RM_IHPSG13_1P_BITKIT_*` cells (found by the scratch DRC probe). Library
  cells the design does not use are dropped; the output has one top cell.
- **Empty cells.** A cell the DEF instantiates that ends up empty fails the
  stream, and the log names it with its instance count. The pad ring included
  (`sg13g2_IOPad*`, `sg13g2_Corner`, `sg13g2_Filler*`, `bondpad_70x70`): the
  IO allow-list `GDS_IO_ALLOW` is empty since Phase 19 Stage C, and the log
  reports `empty allowed cells: 0`. Before that, the pre-release IO cells
  (`ixc013_*`, `vddpad`, `corner`, …) had no GDS and streamed empty; DEFs of
  runs before `public-io-ring` stream only from an earlier commit. Empty
  sub-cells shipped inside the SRAM GDS files are only counted.
- **Cost.** On run `45365266924`'s 1.74 GB DEF: a 210 MB `basilisk.gds.gz`
  GDS (about 2 GB uncompressed), 6.3 GiB peak memory, 1,962 empty IO
  instances (12 cells). 13.7 min in `newt-eda` under amd64 emulation on an
  M3 Max, 6.5 min of it reading the DEF; the scratch probe streamed the same
  DEF in 110 s in its own image. The lane step has a 30 min timeout.

## Seal ring and minimal DRC (`target/ihp13/klayout/`)

After the stream, the GDS gets IHP's seal ring and a minimal DRC with an IP
waiver list (`docs/infra-plan.md` Phase 19 Stage B; change
`seal-and-drc-gds`).

```bash
make drc-tech     # fetch IHP's KLayout tech once (pinned IHP-Open-PDK commit)
make seal [GDS_DEF=...] [SEAL_MARGIN=42]   # needs out/basilisk.gds.gz and the DEF
make drc [DRC_JOBS=1]                      # needs out/basilisk.sealed.gds.gz
```

- **KLayout tech.** `run_drc.py`, the rule decks and the seal-ring PCell code
  come from IHP-Open-PDK `e73adb40` (`IHP_KLAYOUT_REV` in `klayout.mk`),
  sparse-fetched into `target/ihp13/klayout/klayout-tech/` (ignored by git). The
  PDK submodule's views stay at `4fdc719`. A stamp file makes the fetch a
  no-op once done. Moving `IHP_KLAYOUT_REV` refetches it.
- **Seal.** `scripts/seal.sh` reads the die area from the DEF, generates the
  ring with the PDK's `sealring_code.py` (`scripts/seal_ring.py`) at die +
  `SEAL_MARGIN` µm per side, and places the chip inside it
  (`scripts/merge_seal.py`). Outputs: `out/basilisk.sealed.gds.gz` (top cell
  `iguana_chip_sealed`) and `out/basilisk.seal.log`. Since Stage C the GDS
  has the real pad ring, with bondpads at the die edge: the seal ring around
  it was checked with the minimal DRC below on the pad ring alone (change
  `public-io-ring`; no items, #118).
- **DRC.** `scripts/drc.sh` runs `run_drc.py --minimum_drc --no_density
  --no_feol --run_mode=deep` into `out/drc-minimal/`, then
  `scripts/drc_summary.py` writes `drc-summary.txt`: per rule, the total,
  waived and not-waived counts with where they were found; the first 20
  locations of every not-waived rule; unused waivers; and `non-waived: N`.
  It exits 0 only when every item is waived, 1 otherwise or when a waiver
  names a rule the report doesn't have, and 2 on bad input or a crashed
  runner. `run_drc.py`'s own status (1 for any item) is not used.
- **Waivers.** `klayout/drc-waivers.yaml` lists, per macro top cell
  (shell pattern), the rules waived inside it, each with a reason and the
  evidence run. An item is waived only when its rule is listed for the macro
  it lies in, found from its cell or, for top-level items, its location.
  Today: the delay line's `Pas.a`, `Pas.b`, `M2.a`, `forbidden.pemwind`.
- **No FEOL.** As in croc. With FEOL on, the deck builds full-chip
  connectivity for the n-well net rules, which did not finish in 23.5 h on
  this die. The SRAMs' `Cnt.a` items (bar contacts as shipped) are
  therefore not reported.
- **Cost.** On run `45365266924`'s die, on the lane VM: seal under 5 min;
  DRC 69 min with one job at a 29.5 GB peak. Each extra `DRC_JOBS` starts
  another KLayout per rule table, each loading the whole layout. Locally, a
  Docker VM needs well over 20 GiB.
- **Lane.** The "Seal + minimal DRC" step runs after "Stream GDS" when a GDS
  exists (best-effort, 120 min), uploads `basilisk-pnr-drc` (sealed GDS,
  seal log, `drc-minimal/`) and adds a line to the run summary
  (`scripts/drc_summary_line.sh`). Non-waived items never fail the run.

## Logo and die render (`target/ihp13/artistic/`)

After the seal, [ArtistIC](https://github.com/pulp-platform/artistic) puts a
logo on TopMetal2 and renders the die (`docs/infra-plan.md` Phase 19 Stage E;
change `chip-artwork`).

```bash
make logo [GDS_DEF=...]     # needs out/basilisk.sealed.gds.gz; writes out/basilisk.logo.gds.gz
make drc DRC_GDS=$PWD/target/ihp13/klayout/out/basilisk.logo.gds.gz DRC_TOP=basilisk_chip
make render GDS_DEF=...     # needs the logo GDS and the final DEF; writes out/render/
make artwork GDS_DEF=...    # logo, then render
```

- **ArtistIC** is fetched at croc's pin (`ARTISTIC_REV` in `artistic.mk`) into
  `target/ihp13/artistic/artistic/` (ignored by git), like the KLayout tech.
  `newt.toml` is the project. Each run writes `newt.gen.toml` from it with
  the real paths: sealed GDS, IHP's `sg13g2.lyt`, logo GDS, DEF, macro LEFs and
  the seal offset. ArtistIC's intermediate files go to `artistic/work/`.
- **Artwork slot.** `make logo` takes `target/ihp13/artistic/src/logo.svg`,
  else `src/logo.png`, else `src/logo_placeholder.svg`. The placeholder shows
  "newt", the thesis line, the date and the git revision. Which one was used
  is the first line of `out/basilisk.logo.log`. The checked-in `logo.svg`
  (KSE, the newt, "Newt") is traced from the colour original
  `src/logo_source.png` by `scripts/logo_to_svg.sh --spots --stamp <png> <svg>`: it
  flattens transparency onto white, thresholds at 50% and crops to the
  inked area, then traces with potrace. Metal is one bit per feature, so
  the colour is lost either way. `--spots` also cuts the newt's black body
  spots out as holes. They are darker than the body, so otherwise they
  vanish into the metal. `--stamp` adds `{{date}}` and `{{git_revision}}` bottom
  right. ArtistIC fills them in at `logo prepare` with the build date and the
  short HEAD revision.
- **Logo.** It is fitted into 4,200 × 4,200 µm at the die centre (by height: about 3,470 × 4,200 µm), as 4 µm TopMetal2
  squares at a 6 µm pitch, each kept 2 µm from existing TopMetal2. Squares
  that would come closer are left out along the power-grid stripes
  (2,356 of 13,019 with the 1,500 µm placeholder). The output's top cell is
  `basilisk_chip`, holding `iguana_chip_sealed` unchanged and `basilisk_logo`.
  It also writes `out/basilisk.logo_merge.json` (placed/rejected counts) and
  `out/basilisk.logo_geometry.svg`.
  `scripts/check_logo_clearance.py --gds out/basilisk.logo.gds.gz` checks
  the spacing independently.
- **DRC input.** `make drc` checks the sealed GDS by default. With
  `DRC_GDS`/`DRC_TOP` it checks the logo GDS. The lane does that whenever
  the logo GDS exists, so the DRC covers the logo. The waiver list never
  covers logo shapes.
- **Render.** `render generate`/`compose` draw the routing layers (Cont …
  TopMetal2, TopMetal2 translucent white) to
  `out/render/basilisk_render.{png,jpg,pdf}`, 4,096 px wide plus the shadow
  margin. `render annotate` adds the module outlines from the DEF
  (`basilisk_modules.*`): CVA6, both Keccak units, LLC, iDMA, the
  peripherals. The regions don't overlap
  (`method = "density"`), so the SRAM macros, which sit inside CVA6 and the LLC, are
  drawn as part of those. `scripts/check_outline_modules.py
  newt.gen.toml <def>` lists how many DEF components each module key
  selects, and fails on a key that selects none.
- **Tools.** KLayout, Inkscape, potrace, Pillow, img2pdf, NumPy, SciPy and
  Shapely, all in `newt-eda`. Python ≥ 3.11.
- **Cost.** Locally under amd64 emulation, on run `45365266924`'s die, with
  the 4,200 µm logo: logo 26 min at a 5.1 GiB peak; render generate 41 min
  (5.1 GiB), compose 4 min (1.8 GiB), annotate 32 min (5.2 GiB). Native
  amd64 on the lane VM is much faster. In lane run `46542414273`, `make logo`
  took 2.7 min, the minimal DRC of the logo GDS 71 min (28.9 GiB peak in
  scratch run `46503198674`, as for the sealed GDS), and `make render` 6.5 min.
- **Local caveat.** On a macOS Docker bind mount, `render annotate` writes its
  outputs but then exits 1. It can't remove its empty temp directory under
  `work/`. On Linux, including the lane, it exits 0.
- **Lane.** "Logo (make logo)", "Minimal DRC (make drc)" and "Render (make
  render)" run after "Seal (make seal)". Each is best-effort and never fails
  the run. `basilisk-pnr-artwork` carries the logo GDS, its log, merge
  JSON, geometry SVG, the render log and `render/`. The run summary gets a
  line from `artistic/scripts/artwork_summary_line.sh`.

## Fill and full DRC (`target/ihp13/klayout/`, `.github/workflows/signoff.yml`)

The finished GDS gets IHP's fill and the full DRC rule set
(`docs/infra-plan.md` Phase 19 Stage D; change `fill-and-signoff-drc`).

```bash
make fill [FILL_GDS=...] [FILL_WINDOW=500] [FILL_JOBS=8]  # logo GDS if present, else the sealed GDS; writes out/basilisk.filled.gds.gz
make drc-full [DRC_FULL_JOBS=3] [DRC_NET_TIMEOUT=8h] [DRC_FULL_PARTS="nwell main"]
```

- **Fill.** `scripts/fill.sh` runs IHP's filler macros in three passes, one
  layer group each: Metal (Metal1–Metal5) and TopMetal (TopMetal1–2) through
  the KLayout tech's `scripts/filler.py`, then ActGatP (Activ, GatPoly)
  window by window through `scripts/fill_windowed.py`. Flat, the ActGatP
  macro peaked at 124 GiB on the full die and was killed on the 128 GB VM
  (signoff run 48912717452): its keep-outs are grown copies of every Cont,
  Activ and GatPoly shape (85 M, 25 M and 18 M flat), and its memory grows
  faster than the shape count (10 GB for a dense 1 mm² crop with 3.5 M Cont).
  KLayout's tiled mode does not help: it keeps each intermediate layer flat
  for the whole die. `fill_windowed.py` cuts the die into `FILL_WINDOW` µm
  squares, clips each with a 20 µm margin into its own GDS, and runs the
  unchanged macro on `FILL_JOBS` of them at a time, each in its own KLayout
  process; the macro's fill area (`EdgeSeal.holes`, which a clipped ring
  does not have) comes from a marker layer drawn from the seal ring's hole.
  Each window keeps the fill placements whose origin it owns; the fill grid
  is fixed to the layout origin, so the result is the flat one: identical
  Activ/GatPoly fill on the test chip with 40 µm windows and on the dense
  1 mm² crop with 250 µm windows (1.8 GB instead of 10 GB). The ActGatP peak
  memory in the summary is its largest single process, not the sum over the
  windows running at once. The filler writes datatype 22
  only, inside the seal ring (`EdgeSeal` holes), clear of existing metal and
  of `*_nofill`/`NoMetFiller`, so it runs after seal and logo. A GDS without
  `EdgeSeal` (39/0) is refused. After the last pass, `scripts/gds_stats.py`
  checks that every non-fill layer has the same shape count as the input;
  any difference fails the target. `out/fill/fill-summary.txt` gives each
  pass's runtime, peak memory and fill shapes added per layer; the logs are
  `out/fill/fill-<pass>.log`. The filler runs without `-n sg13g2` and without
  `KLAYOUT_PATH`: the tech's autorun would load the PCell library, which needs
  Python packages `newt-eda` does not have, and the macros need neither.
- **Full DRC.** `scripts/drc_full.sh` runs `run_drc.py --run_mode=deep --mp=1`
  once per part, each in `out/drc-full/<part>/`:
  - every FEOL and BEOL rule table (`--table=<t>`; the names come from the
    deck's files, so a new table joins without a list to edit);
  - `main` (`--no_feol --no_beol --no_density`: forbidden, pin, offgrid and
    angle, then the extra rules `sg13g2_maximal`);
  - `density` (`--density_only`);
  - the net-based parts last, each under `timeout -s KILL $(DRC_NET_TIMEOUT)`
    (KILL: KLayout survives TERM, and would outlive `run_drc.py`):
    the `nwell` and `nbulay` tables, the only ones that build chip-wide
    connectivity, and `antenna` (`--antenna_only`).

  At most `DRC_FULL_JOBS` parts run at a time; each holds the whole layout.
  A part is `ok` when it leaves exactly one report and no Python exception
  (`run_drc.py` exits 1 on any item, so its status is not used), `timeout`
  when a net-based part hits its limit, else `failed`. `out/drc-full/parts.tsv`
  lists status, seconds and peak RSS per part (`scripts/measure.sh`: GNU
  `time`, else Python's rusage).
- **Summary.** `drc_summary.py --check full --parts parts.tsv` writes
  `out/drc-full/drc-summary.txt`: the parts table, then the per-rule table
  of the minimal DRC, `waived: N`, `timed out: <parts>` and
  `non-waived: N`. It exits 1 when a non-net-based part did not finish, an
  item is not waived, or a waiver in scope names an unknown rule. A
  timed-out net-based part alone does not fail it; the waiver rules it could
  have defined are listed as "not checked (part timed out)".
- **Waiver scope.** Each `drc-waivers.yaml` entry may carry
  `checks: [minimal]`, `[full]` or both (the default). `make drc` passes
  `--check minimal`, so a FEOL-only waiver such as the SRAMs' `Cnt.a` can
  carry `checks: [full]` without tripping the minimal check's unknown-rule
  guard. A full-check waiver for shipped IP needs the same rule reported on
  that cell's own GDS checked alone. Items in a fill cell (`*_FILL_CELL`) or
  in `basilisk_logo` are never waived.
- **Lane.** `signoff.yml`, dispatch only, on the self-hosted VM. Inputs:
  `pnr_run` (required), `gds` (`auto`, `logo`, `sealed`), `parts` (empty =
  all, `none` = fill only, or a subset), `net_timeout_hours` (8), `drc_jobs`
  (3), `filled_from` (an earlier signoff run whose filled GDS to reuse). It
  downloads `basilisk-pnr-artwork` / `basilisk-pnr-drc` from that run and
  fails before fill, naming the artifact, when it is missing or expired.
  It uploads `basilisk-signoff` (filled GDS, `fill/`, `drc-full/`, 30 days)
  whatever the outcome; the run summary comes from
  `scripts/drc_full_summary_line.sh`. Like `pnr.yml` it starts the VM and its
  stop job deallocates it only when no synth, P&R or other signoff run is
  active; `pnr.yml`'s stop job and `vm-watchdog.yml` count signoff runs too.
  The job ceiling is 48 h.
- **Local test.** `klayout/test/make_testchip.sh` builds a 300 × 300 µm sealed
  test chip (standard-cell rows, Metal1–Metal5 stubs, a TopMetal2 logo
  stand-in) and an unsealed copy. Locally under amd64 emulation, fill takes
  about 25 s per pass and each DRC part 35–45 s on it.

## Notes from real bring-up (task 2.4)

- **A sibling workflow's checkout destroyed a finished run's checkpoints
  (2026-09-15).** Run 34783899813 — Run A of `post-merge-ci-verification`,
  ~26h and ~$32 — finished its `pnr` job at 22:02:34Z with `grt ok`. The
  nightly `synth.yml` run 34820756433 was assigned the shared runner 2s
  later and its own `actions/checkout` ran `git clean -ffdx` at 22:02:40Z,
  6s after `pnr` ended, wiping the untracked
  `target/ihp13/openroad/save/`. `upload-checkpoints` did not get the runner
  until 00:31:40Z — 2.5h later, after the synth run finished — found an
  empty directory, printed "nothing to upload (pnr job may have failed
  before floorplan)" and exited 0. The `pnr` job had in fact succeeded; the
  run simply had no durable output, which only surfaced when a resume was
  attempted. Neither guard covered it: `concurrency: group: pnr` serializes
  `pnr.yml` runs against each other, and the `stop` guard only decides
  whether to power the VM off. **Fixed** by `pnr.yml`'s "Export checkpoints
  out of the shared workspace" step (change `pnr-checkpoints-outside-workspace`):
  the `pnr` job moves the checkpoints to `/home/newt/pnr-export/<run_id>`
  before it ends, mirroring what `restore-checkpoints` already did in the
  inbound direction, and `upload-checkpoints` reads only from there and now
  fails loudly rather than quietly if a successful flow left it nothing.
- Manual out-of-band work on the shared VM workspace (e.g. driving the flow
  directly via `docker exec` instead of through `pnr.yml`) has **no
  collision protection** — a real scheduled `synth.yml`/`pnr.yml` run's
  `actions/checkout` will `git clean` the workspace mid-run and silently
  destroy every checkpoint and report built up so far. `pnr.yml`'s
  concurrency guard only protects scheduled/dispatched runs against each
  other, not this case.
- `grt`'s `global_route` call started out unmodified from the original
  `chip.tcl` (`-congestion_iterations 80 -allow_congestion`) — the gap was
  that `chip.tcl`'s interactive session had no external timeout to race
  against, while the unattended flow's CI-safety timeout does. Two full
  timeout-killed attempts (4h, then 8h) later, `-verbose` finally gave real
  per-iteration timing (`GRT-0102 Start extra iteration N/80`, ~15min each,
  after ~7h of initial routing/NDR-disable work first) — extrapolated, 80
  iterations is a ~27h+ total run. Cut to `-congestion_iterations 20`
  (~11–13h total) as a result; `PNR_TIMEOUT_GRT` correspondingly raised to
  16h (`57600`) for margin.
- The first real `pnr.yml` run at `-congestion_iterations 20` (16h
  timeout) *still* timed out, and the real log data changed the diagnosis:
  iterations 1–14 all completed back-to-back with zero congestion-repair
  work logged (no `GRT-0273` lines at all), then iteration 15 itself
  triggered a cascade of "Disabled NDR" warnings across 63+ clock nets that
  never finished — "Start extra iteration 16/20" never appeared even after
  10+ hours inside iteration 15 alone. Not generic slowness a bigger
  timeout would fix — iteration 15 specifically (at whatever congestion
  state exists after 14 real rounds) hitting a relaxation cascade with no
  observed sign of terminating. Cut to `-congestion_iterations 14` to stop
  before ever entering it, rather than gambling more VM time on a step
  that never completed once.
- `pnr.yml`'s "Place and route" step had two real, previously-invisible
  bugs, each only surfacing on the first real end-to-end run (task 3.2):
  missing `-f openroad.mk` (there's no default `Makefile` in
  `target/ihp13/openroad/`, so this failed instantly with "No rule to make
  target 'run-pnr'") and missing `PROJ_NAME=basilisk` (the step bypasses
  the root `Makefile`/`iguana.mk` — the only place `PROJ_NAME` actually
  gets set to `basilisk` instead of `openroad.mk`'s bare `iguana_chip`
  default — so it looked for a netlist file that was never produced).
  `actionlint` can't catch either class of bug; both needed a real run to
  surface. Every manual bring-up invocation all through task 2.4 had both
  right; only the workflow step didn't.
- `synth-all` (~3h on this design) is cached in `pnr.yml` — added after
  three P&R-only-bug retries in a row each re-paid that ~3h for
  byte-identical output. **The original `actions/cache` implementation of
  this never produced a single hit** (found 2026-09-11, after eight runs),
  for two independent reasons: (1) Actions caches are scoped per ref, and
  because every bring-up run is triggered by a fresh tag — itself a
  workaround for `workflow_dispatch` not being registered until this
  branch merges — each run could only read caches written by its own tag
  or by the default branch, never by a sibling tag; (2) the key hashed
  *generated* pickle output, which isn't byte-reproducible (`pnr-bringup-6`
  → `-7` changed no RTL at all, yet the key moved). Both are fixed: the
  cache now lives on the VM's OS disk (mounted into the job container as
  `/synth-cache`, outside the git working tree that `actions/checkout`
  wipes, and on the disk that survives this lane's own deallocate cycle),
  and the key is a SHA-256 over `git rev-parse HEAD:<path>` tree hashes of
  every tracked input that can change the netlist (`Bender.{yml,lock}`,
  `hw/`, `target/ihp13/{yosys,pickle,pdk,src}`, `Makefile`, `iguana.mk`,
  `tools.mk`) plus the yosys version string. Git tree hashes are
  content-addressed, so the key is stable whenever the inputs are — it is
  identical across `pnr-bringup-4` through `-8`, every one of which paid
  full synthesis — and submodule pins come along for free, since a
  submodule appears in its parent tree as its commit SHA (this is what
  puts the PDK's liberty files in the key). The yosys version is included
  because the image tag (`:dev`) is mutable. Entries are marked
  `.complete` only after the copy finishes, so a run interrupted mid-write
  — this lane's known failure mode — can't be mistaken for a usable entry;
  the newest 5 are kept, and every cache write failure degrades to a
  warning rather than failing the run.
- `pnr-bringup-5` (run 34127033481) reached `grt ok` a second time (14/14
  iterations, clean) — confirmed only by reading `pnr_status.log` directly
  off the VM's disk — but the overall GitHub Actions job was still declared
  `failure`, ~10h after its last log line, with GitHub's own annotation:
  "the self-hosted runner lost communication with the server". Root cause:
  `run_pnr.sh`'s `run_stage_once` piped every stage's full stdout (already
  captured separately to `reports/pnr_<stage>.log` via openroad's own
  `-log`) a second time into the Actions job's *live* log stream via
  `gawk`. `grt.tcl`'s `-verbose global_route` dumped ~5,472 individual net
  names in under 50ms; the runner's live-streaming channel choked on that
  burst and the connection never came back, even though the underlying
  `openroad` process kept running fine and `grt` itself completed
  successfully hours later. **Fix**: `run_stage_once` now redirects the
  gawk-timestamped copy into `${logfile}.timestamped` (still uploaded via
  "Upload reports and logs", which already grabs the whole `reports/`
  directory) instead of mirroring it to stdout/the Actions log — every
  progress check this bring-up effort has done went through reading these
  `-log` files off the VM directly, never the Actions UI's live tail, so
  this costs no visibility and removes the failure mode outright.
- `pnr-bringup-6` (run 34224904566) is the **first `pnr.yml` run ever to
  complete with a clean GitHub Actions verdict** — `start`/`pnr`/
  `upload-checkpoints`/`stop` all `success`, no runner-communication-loss
  failure, confirming the fix above holds under the real ~27h workload it
  was built for (including `grt.tcl`'s own `-verbose` burst). But
  `pnr_status.log` tells the fuller story: `grt_repair failed exit=124
  attempts=1` — it hit its `PNR_TIMEOUT_GRT_REPAIR=57600` (16h) ceiling
  exactly, even with its `global_route` calls already bounded the same way
  as `grt.tcl`'s. `drt`/`final` were skipped as `predecessor-failed`, so no
  `out/basilisk.final.def` was produced — `run_pnr.sh` still exits 0
  (`grt_repair` is best-effort, design D4), so GitHub's `success` verdict
  doesn't mean a DEF exists. Root cause is structural, not a residual bug:
  `grt_repair.tcl` chains three route/repair phases (an incremental round,
  a full "GRT (2)" re-route comparable in cost to `grt.tcl`'s own ~9h pass,
  then another incremental round) — 2–3x `grt.tcl`'s own budget. Decision:
  rather than guess at a bigger timeout blind, `pnr.yml` now passes
  `PNR_SKIP_GRT_REPAIR=1` to get `drt`/`final` actually exercised and
  producing a real DEF off `grt`'s own checkpoint first; `grt_repair`'s own
  timeout/tuning is deliberately deferred until after that.
