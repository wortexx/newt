# Tasks

**Cost legend:**

- **[edit]**: plain editing, no EDA tools.
- **[eda]**: needs `newt-eda` locally; seconds to minutes.
- **[long]**: a long local run, hours.
- **[lane]**: a CI lane run on the VM. Signoff is many hours, with a 48 h ceiling.

The cheap gates come first, all on a small test layout. That layout is a few hundred µm of standard cells and a TopMetal2 shape, inside a seal ring made by `scripts/seal_ring.py`. It exercises fill, every DRC part, the time limit and the waiver scope in minutes. The lane runs on `48740858196`'s logo GDS come last. Its artifacts expire around 2027-01-10.

## 1. Test layout and fill

- [x] 1.1 **[eda]** Build the small test layout (`scripts/make_signoff_testchip.py` or a fixture script under `target/ihp13/klayout/test/`): standard cells, Metal1–Metal5 routing stubs, a TopMetal2 rectangle as a stand-in for the logo, and a seal ring at about 300 × 300 µm. A variant without the seal is the negative case. Verify: KLayout opens both, and `EdgeSeal` (39/0) is present only in the sealed one.
- [x] 1.2 **[eda]** `scripts/fill.sh` and `make fill` (`FILL_GDS`, default the logo GDS, else the sealed GDS). It sets `PDK_ROOT`, `PDK` and `KLAYOUT_PATH` for the fetched tech, checks for `EdgeSeal`, then runs three `filler.py` passes (Metal, TopMetal, ActGatP; design D1), logging runtime and fill-shape counts per layer for each. Verify on the test layout: it writes `out/basilisk.filled.gds.gz` with the input's top cell; fill appears only on datatype 22, inside the seal and clear of the TopMetal2 stand-in; and the unsealed variant exits non-zero with the "no seal ring" message.
- [x] 1.3 **[eda]** Check that the drawing layers are unchanged (design D1): compare per-layer shape counts, input against output, for every non-filler layer, and exit non-zero on a difference. Verify: passes on the test layout, and fails when a test edit adds one Metal1 shape to the output.

- [x] 1.4 **[eda]** Windowed ActGatP pass (design D1; added after 5.1's first dispatch, run 48912717452, was killed in the flat ActGatP pass at 124 GiB). `scripts/fill_windowed.py`, `FILL_WINDOW` (500 µm) and `FILL_JOBS` (8). Verify: on the test chip with 40 µm windows and on a dense 1 mm² crop of the reference GDS with 250 µm windows, Activ and GatPoly fill equal the flat macro's (XOR empty, no duplicate placements); the crop's peak memory drops from 10 GB flat; `make fill` still passes the drawing-layer check.

## 2. Full DRC

- [x] 2.1 **[eda]** `scripts/drc_full.sh` and `make drc-full` (`DRC_FULL_GDS`, default the filled GDS; `DRC_FULL_JOBS=3`; `DRC_NET_TIMEOUT=8h`; `DRC_FULL_PARTS` for a subset). Each part runs in its own run directory (design D2 table). Table names come from the deck directories; `parts.tsv` gets status, seconds and peak RSS. Verify on the filled test layout: every part ends `ok`, each with one `.lyrdb`, and `parts.tsv` lists 12 FEOL, 19 BEOL, `main`, `density`, `nwell`, `nbulay` and `antenna`.
- [x] 2.2 **[eda]** Time limit and failure handling. Verify:
  - with `DRC_NET_TIMEOUT=1s`, `nwell`, `nbulay` and `antenna` are `timeout`, and no KLayout process is left afterwards (`pgrep klayout` is empty);
  - a forced crash in one table (bad `-rd` value through a test hook, or a truncated GDS) gives `failed` for that part while the others still run.
- [ ] 2.3 **[eda]** Peak RSS: check that `/usr/bin/time` is in `newt-eda`. If it is not, add the `time` package to the image's final stage. Verify: `parts.tsv` has a non-zero peak RSS for every part that finished. If the image changed, `docker-image.yml` builds it, and the lanes use the new tag.

## 3. Summary and waivers

- [x] 3.1 **[eda]** `drc_summary.py`:
  - `--check minimal|full` and the waiver `checks` field, with both checks as the default (design D3);
  - `--parts parts.tsv` and the per-part table;
  - "not checked (part timed out)" for waivers whose rules belong to a part that timed out;
  - the exit status of design D4.

  `drc.sh` passes `--check minimal`. Verify on the test layout:
  - a full-only `Cnt.a` waiver does not change `make drc`'s result and is not reported as unknown;
  - in the full summary, the same waiver is used;
  - a minimal-scope waiver naming a made-up rule still fails `make drc`;
  - an item in a fill cell or in the TopMetal2 stand-in is never waived.
- [x] 3.2 **[eda]** Re-run `make drc` on `48740858196`'s logo GDS, or on a local copy of the sealed GDS if one is cached. Verify: `non-waived: 0` with the same four delay-line rules and counts as before (no regression from 3.1). *Done as a re-summary:* `drc_summary.py --check minimal` on the lane's own minimal report of `48740858196`'s logo GDS (`basilisk-pnr-drc`). The runner and its options are unchanged, and a fresh run needs about 30 GB, more than the local Docker VM. Result identical to the lane's summary (Pas.b 2,429, Pas.a 611, forbidden.pemwind 62, M2.a 2, `non-waived: 0`, exit 0), plus the new `waived: 3104` line. The next P&R lane run exercises `make drc` end to end.
- [x] 3.3 **[edit]** Full-DRC variant of `drc_summary_line.sh` for the lane summary: parts ok, failed and timed out, plus waived and not-waived totals. Verify on 2.1's and 2.2's outputs.

## 4. Signoff lane

- [x] 4.1 **[edit]** `.github/workflows/signoff.yml` (design D5):
  - `workflow_dispatch` only, with the inputs `pnr_run`, `gds`, `parts`, `net_timeout_hours`, `drc_jobs` and `filled_from`;
  - jobs `start`, `signoff` and `stop`, with the container and options copied from `pnr.yml`'s `pnr` job;
  - cross-run artifact download that fails with the artifact's name when it is missing;
  - `basilisk-signoff` upload `if: always()`;
  - a summary step;
  - `concurrency: signoff`.

  Third-party actions are pinned by SHA. Verify: `actionlint` is clean, and the guard and SHA conventions match `pnr.yml` (by review).
- [x] 4.2 **[edit]** Count `signoff.yml` runs in `pnr.yml`'s `stop` guard and in `vm-watchdog.yml`. The signoff `stop` guard also counts other signoff runs. Verify: `actionlint`, and a dry read of the three guard scripts shows each counting the other two workflows.
- [x] 4.3 **[edit]** Docs:
  - `docs/pnr-pipeline.md`: the fill and full-DRC targets, and the signoff lane;
  - `AGENTS.md`: the command reference gains `make fill` and `make drc-full`, and the CI lanes table gains signoff;
  - `docs/infra-plan.md` Stage D: the plan, pointing at this change.

  Verify: `markdownlint` is clean on the edited files.
- [x] 4.4 **[edit]** `openspec validate fill-and-signoff-drc --strict` passes. The fast lane (lint, sw, unit and SoC sim, coprocessor synth) is green on the PR. Verify: command output and the PR checks.

## 5. Signoff on the reference run

These run after the PR merges, from `main`. The lane needs `signoff.yml` on the default branch to be dispatched.

- [ ] 5.1 **[lane]** Fill-only measurement: dispatch `signoff.yml` with `pnr_run=48740858196` and `parts=none` (fill only). Verify: the run succeeds, the filled GDS is in `basilisk-signoff`, and the fill log gives runtime and shape counts per pass. Record peak memory from the job log.
- [ ] 5.2 **[lane]** Full signoff: dispatch with `pnr_run=48740858196` and the defaults, or with `filled_from` set to 5.1's run to reuse its filled GDS. Verify: every non-net-based part is `ok`, the net-based parts are `ok` or `timeout`, and `drc-summary.txt` classifies every item.
- [ ] 5.3 **[eda]** Waivers for shipped IP. For each rule with items that are not waived and that lie in an SRAM, `sg13g2_io` cell, bondpad or delay line, run the same part on that cell's own GDS alone (design D3). Where the item reproduces, add a waiver (with `checks`, reason and evidence). Verify: `drc_summary.py` re-run on 5.2's reports (no new lane run) shows those items as waived. Items in fill, the logo, standard cells or top-level geometry stay not waived.
- [ ] 5.4 **[edit]** Record the result in `docs/infra-plan.md` Stage D (design D6):
  - the run ID and the GDS checked;
  - fill runtime and shape counts per pass;
  - status, runtime and peak memory per part;
  - waived and not-waived counts by rule;
  - open-question answers (net-based runtimes, logo clearance, density).

  Open one GitHub issue per rule that still has items not waived, and link it. Tick Stage D. Verify: no rule with items is left without a waiver or an issue.

## Workflow follow-up

- After 5.3 adds waivers, a second signoff dispatch with `filled_from` confirms the summary counts on the lane. This is optional if 5.3's local re-summary matches.
- Archive the change. Archiving syncs `chip-finishing` and `ci-pipeline`.
- Possible follow-ups, from the design's risks: tiled fill or tiled net-based checks if they do not fit; a fill retune for density; fixes for any open findings; LVS as its own item.
