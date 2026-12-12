## Context

Stages A, B, C and E of Phase 19 are done.
- **Layout:** the P&R lane streams the routed DEF to GDS, seals it, merges the logo and renders the die. Reference run `48740858196` (`main` at `ee43c26`) gives `basilisk.logo.gds.gz`, top cell `basilisk_chip`, inside the 7,562 × 6,622 µm seal.
- **Minimal DRC:** `make drc` runs IHP's `run_drc.py --minimum_drc --no_density --no_feol --run_mode=deep --mp=1`. It takes 69–78 min at a 29.5 GB peak on the VM. `drc_summary.py` classifies the items against `drc-waivers.yaml`. The result is `non-waived: 0`, with four delay-line waivers.

What is missing for a shuttle submission:
- **Fill.** There is no fill, so density cannot pass.
- **Full rule set.** The rule set is not run in full: FEOL, density, antenna, offgrid, angle and the extra rules are all off.
- **FEOL attempt.** The one earlier full-FEOL attempt (scratch run `46058519828`) ran 23.5 h at 24 GB without finishing. In the pinned deck (`ihp-sg13g2.drc`, `e73adb40`), only the `nwell` and `nbulay` tables need chip-wide connectivity (`conn_tables = %w[nwell nbulay]`, `nwell_drw.nets`). A table run without them does not build it.

What the pinned tech provides:
- **Filler.** `libs.tech/klayout/tech/scripts/filler.py` runs three macros (`sg13g2_filler_ActGatP.lym`, `_Metal.lym`, `_TopMetal.lym`). Each can be turned off with `-rd no_activ|no_metal|no_topmetal`. The macros fill `EdgeSeal.holes`, the inside of the seal ring, minus existing metal grown by the filler spacing, `TRANS`, `*_nofill` and `NoMetFiller`. They write datatype 22 and skip their Qt dialog in batch mode. Croc runs the filler in two passes, `--fill-metal` and then `--fill-activ`.
- **`run_drc.py` modes.**
  - `--table=<t>` runs one table. In table mode, antenna, density and the extra rules are off.
  - `--density_only` and `--antenna_only` run those decks alone.
  - Without `--table`, single-process mode runs the main deck, then antenna, density and `sg13g2_maximal` according to their flags.

Constraints:
- **VM:** `Standard_E16ds_v5`, with 16 vCPU and 128 GB. It is shared and serialized with the synth and P&R lanes.
- **Azure access:** OIDC only.
- **Actions:** third-party actions pinned by SHA.
- **Artifacts:** retained 30 days, so `48740858196`'s expire around 2027-01-10.

## Goals / Non-Goals

**Goals:**
- `make fill`: a filled copy of the finished GDS, made with IHP's own filler.
- `make drc-full`: every rule IHP's runner offers, on the filled GDS.
  - Each part has its own report, so one slow or failing part does not hide the rest.
  - The net-based parts have time limits, so the job always ends with a result.
- One waiver list for both checks, with each entry scoped to the minimal check, the full check or both.
- A dispatch-only signoff lane that runs both on any P&R run's finished GDS, without touching the P&R lane's runtime.
- One recorded signoff result on `48740858196`, with every item classified.

**Non-Goals:**
- LVS.
- Parasitic re-extraction or PPA with fill.
- Fixing the findings: fixes get their own issues and changes.
- Tiling or rewriting IHP's net-based checks.
- Running fill or full DRC inside `pnr.yml`.
- Making full DRC a merge gate.

## Decisions

### D1 — IHP's KLayout filler on the finished GDS, one pass per layer group

`make fill` runs `filler.py` three times, chained: Metal, then TopMetal, then ActGatP. Each pass turns off the other two groups, writes its own log, and records its own runtime and fill-shape count per layer. The input is `FILL_GDS`. It defaults to `out/basilisk.logo.gds.gz` when that file exists and to the sealed GDS otherwise. The output is `out/basilisk.filled.gds.gz`. `scripts/fill.sh` sets the environment the macros read: `PDK_ROOT` and `PDK` point at the fetched `klayout-tech`, and `KLAYOUT_PATH` lets `-n sg13g2` find the tech. It checks that the input has `EdgeSeal` (39/0) before filling, and afterwards checks that every non-filler layer is unchanged, by comparing per-layer shape counts.

- *Why not OpenROAD `density_fill`?* It would fill in the DEF before seal and logo exist, so it would neither see the logo's TopMetal2 nor stop at the seal ring. It needs its own fill-rules JSON for SG13G2, and any change to it means a P&R `final` rerun. IHP's filler encodes IHP's own fill rules (`M*Fil`, `AFil`, `GFil`, `TM*Fil`) and is what croc uses.
- *Why three passes rather than one or croc's two?* Croc's second pass (`no_metal`) runs TopMetal fill again. Separate passes give per-group runtime and memory, which this die has never had measured, and let a failure point at one group.
- *Why fill the logo GDS?* It is the layout a shuttle would get. Filling before the logo would put TopMetal fill where the logo goes.
- *Why is ActGatP windowed?* (Added after signoff run 48912717452.) Flat on the full die, IHP's ActGatP macro peaked at 124 GiB and was killed on the 128 GB VM, after the Metal pass (51.8 min, 16.6 GB) and the TopMetal pass (1 min, 3.5 GB) had finished. Its keep-outs are grown copies of every Cont, Activ and GatPoly shape, 85 M, 25 M and 18 M flat (mostly `sg13g2_fill_8`, flip-flops and SRAM bit cells), and its memory grows faster than the shape count: 10 GB for a dense 1 mm² crop with 3.5 M Cont. KLayout's tiled mode was tried first and does not help: tiles bound the computation, but each intermediate layer is still kept flat for the whole die, and the full die went past a 16 GB cap tiled as well as flat. `scripts/fill_windowed.py` instead cuts the die into windows (`FILL_WINDOW`, default 500 µm), clips each with a 20 µm margin (more than the 1.5 µm keep-out plus a 5 µm fill cell) into its own GDS, and runs the macro on each in its own KLayout process, `FILL_JOBS` (default 8) at a time. The macro is unchanged except for its fill area, read from a marker layer drawn from the flat seal ring's hole, since a clipped ring has no hole. Each window keeps the fill placements whose origin it owns. The fill grid is fixed to the layout origin, so this reproduces the flat fill exactly: on the test chip with 40 µm windows and on the dense 1 mm² crop with 250 µm windows (1.8 GB instead of 10 GB), Activ and GatPoly fill XOR to nothing against the flat result. Metal and TopMetal stay flat through `filler.py`; they fit.

### D2 — Full DRC as separate `run_drc.py` invocations

`scripts/drc_full.sh` runs these parts, each in its own run directory under `out/drc-full/<part>/`, all with `--run_mode=deep --mp=1`:

| part | invocation | net-based |
| --- | --- | --- |
| each FEOL table except `nwell`, `nbulay` (12) | `--table=<t>` | no |
| each BEOL table (19) | `--table=<t>` | no |
| `main` | `--no_feol --no_beol --no_density`: forbidden, pin, offgrid and angle, then `sg13g2_maximal` | no |
| `density` | `--density_only` | no |
| `nwell`, `nbulay` | `--table=<t>` | yes |
| `antenna` | `--antenna_only` | yes |

The table names come from listing `rule_decks/feol` and `rule_decks/beol` with `run_drc.py`'s own naming rule (the file stem after its two number fields). A new table in a later deck therefore joins without a list to maintain. The non-net-based parts run first, at most `DRC_FULL_JOBS` at a time, default 3. Each holds the whole layout, and the minimal run peaked at 29.5 GB. The net-based parts follow, each under `timeout -s KILL $(DRC_NET_TIMEOUT)`, default 8 h. GNU `timeout` signals the whole process group, so it reaches the KLayout child that `run_drc.py` spawns. It sends KILL, not TERM: in testing, KLayout survived TERM, `run_drc.py` exited on it, and `timeout` then never escalated, which left the orphaned KLayout running. A timed-out part's result is discarded, so nothing needs a clean shutdown.

The script writes `out/drc-full/parts.tsv` with one row per part: name, net-based, status (`ok`, `failed` or `timeout`), seconds, peak RSS, report path. Status comes from the runner's output, not its exit code: a report file plus no "generated an exception" in the log means `ok`. `run_drc.py` exits 1 on any item at all, so its exit code cannot be used.

- *Why not `--mp=N` over all tables?* Its process pool has no per-table time limit, so `nwell` would hold the job until the job ceiling, and a crashed worker is only logged. It also puts antenna, density and maximal into one pool with no separate status.
- *Why `main` for the extra rules?* `sg13g2_maximal` runs only in non-table mode. Calling KLayout on the deck directly would copy `run_drc.py`'s internal switch list. Turning off FEOL, BEOL and density leaves the cheap forbidden, pin and geometry tables plus maximal, all through the runner's own interface.
- *Why the antenna rules time-limited too?* `antenna.drc` builds net connectivity from diffusion through TopMetal2, the same kind of work that did not finish for FEOL.

### D3 — Waivers scoped per check

Each `drc-waivers.yaml` entry may have `checks: [minimal]`, `[full]` or `[minimal, full]`. Both is the default, so the four delay-line entries apply to both checks unchanged. `drc_summary.py` gains `--check minimal|full` and uses only the entries in scope. Its unknown-rule guard checks those entries against the rules defined by the reports it was given. For the full check, that means the union over every part's `.lyrdb`. A rule whose part timed out cannot be checked that way, so the summary reports it as "not checked (part timed out)" and does not fail on it.

An IP waiver for the full check needs evidence that the item comes from the cell as shipped. The evidence is the same rule reported on that cell's own GDS (the SRAM, `sg13g2_io` cell, bondpad or delay line) when checked alone with the same deck. The waiver records that run. Items in fill cells, the logo, standard cells or top-level geometry are never waived.

- *Why not a second waiver file?* The same macro would then need two entries for the same reason, and the two could drift apart. A `checks` field keeps one entry per macro and rule.

### D4 — One summary over every part

`drc_summary.py` already takes several `.lyrdb` files. It also gains `--parts parts.tsv`. `drc-summary.txt` lists every part's status, runtime, peak memory and item count, then the existing per-rule table (total, waived, not waived, where), then `non-waived: N` and `timed out: <parts>`. Its exit status is 1 when a non-net-based part is `failed` or missing, when any item is not waived, or when a waiver in scope names an unknown rule. A timed-out net-based part alone does not make it fail. The existing `drc_summary_line.sh` gets a full-DRC variant for the lane summary.

### D5 — `signoff.yml`: a dispatch-only lane on the shared VM

Inputs:
- `pnr_run`, required.
- `gds`: `auto`, `logo` or `sealed`. The default `auto` takes the logo GDS when the run has one.
- `parts`: empty means all; `none` means fill only; otherwise a space-separated subset, for measuring or rerunning one part.
- `net_timeout_hours`: default 8.
- `drc_jobs`: default 3.
- `filled_from`: an earlier signoff run whose filled GDS is reused instead of filling again, for rerunning DRC.

Jobs:
- **`start`:** GitHub-hosted, `environment: azure`, OIDC. It runs `az vm start`.
- **`signoff`:** `[self-hosted, self-hosted-synth]`, in the same `newt-eda` container and with the same options as the `pnr` job, `timeout-minutes: 2880`. It has no Azure access and `actions: read`. Steps:
  1. Download `basilisk-pnr-artwork` or `basilisk-pnr-drc` from `pnr_run` with `actions/download-artifact` (`run-id`, `github-token`), failing with the artifact's name if it is missing.
  2. `make drc-tech`.
  3. `make fill`, unless `filled_from` names a run whose `basilisk-signoff` artifact is downloaded instead.
  4. `make drc-full`.
  5. A summary step.
  6. Upload `basilisk-signoff` (filled GDS, fill logs, `drc-full/`), 30 days, `if: always()`.
- **`stop`:** GitHub-hosted, `if: always()`. It uses the same guard as `pnr.yml`, which also counts running or queued `signoff.yml` runs other than its own.

`concurrency: signoff`, with `cancel-in-progress: false`. The guards in `pnr.yml` and `vm-watchdog.yml` also count `signoff.yml`.

- *Why not steps in `pnr.yml`?* The user's call. Fill plus full DRC is likely to take many hours. A rerun of either would otherwise need a P&R resume run. The P&R lane's current 1 h 40 min final-only path stays as it is.
- *Why artifacts and not checkpoints?* The finished GDS exists only as a lane artifact. Blob checkpoints hold OpenROAD `.odb` files, not GDS.

### D6 — Recording the result

After the first full run on `48740858196`, the infra plan's Stage D entry gets:
- the run ID and the GDS it checked;
- the runtime of each fill pass and its shape counts;
- the status, runtime and peak memory of each part;
- the waived and not-waived counts by rule.

Each rule with items that are not waived gets a GitHub issue naming the rule, count, first locations and which macro or geometry they are in. The entry links those issues. Stage D is done when every item is classified, not when non-waived is 0 (user decision, 2026-12-11).

## Risks / Trade-offs

- **Fill runtime and memory on a 49 mm² die are unknown.** Croc calls Activ fill slow on a die far smaller than this one, and the macros run flat. → Separate passes with their own timing (D1). The first lane run can use `parts` to stop after fill, and the 48 h job ceiling bounds it. If a pass will not fit, tiling the fill becomes a follow-up decision with measurements in hand.
- **Running parts in parallel may exceed the VM's memory.** → Default `DRC_FULL_JOBS=3` (about 90 GB if each part peaks like the minimal run). Peak RSS is recorded per part, so the default can be tuned from data.
- **The net-based checks may never finish.** → They are time-limited and recorded as timed out, per the user's decision. FEOL geometry rules other than `nwell` and `nbulay` still run, which covers the design-geometry FEOL class the minimal check left open (Stage B). Unfinished connectivity checks remain a known gap on record.
- **Many IP items in the full rule set** (the SRAMs' `Cnt.a` was 1.18 M in the 2024 probe). → Scoped waivers with standalone-cell evidence (D3). The summary's counts per macro and rule keep these items visible.
- **Artifact expiry.** `48740858196`'s artifacts are gone after about 2027-01-10. → Dispatch signoff before then. Otherwise a final-only P&R rerun (about 1 h 40 min) regenerates the GDS, and the lane names the missing artifact (spec).
- **Fill near the pad ring and bondpads.** The filler excludes only what its exclusion layers mark. → Any resulting item shows up in DRC as not waived, at the pad-ring or top level, and becomes a finding rather than a waiver.
- **Peak RSS measurement.** It needs GNU `time` (`/usr/bin/time -v`) in `newt-eda`. → Check it while implementing. If it is missing, add the `time` package to the image, a small image change through the existing `docker-image.yml` flow.

## Migration Plan

Additive only.
- `make drc` and the P&R lane behave as before: the existing waivers have no `checks` field, so they default to both checks.
- Rollback is reverting the change. No checkpoint, cache key or artifact format moves.

## Open Questions

- Do `nwell`, `nbulay` and antenna finish in 8 h on this die? The first run answers this. The limit stays a dispatch input.
- Does TopMetal fill keep the logo's clearance rules? The full DRC's TopMetal2 tables answer this. A violation would be a filler or logo finding, not a waiver.
- Should density pass with IHP's default fill alone, or will the logo and power grid need `*_nofill` or a fill retune? This is decided only after the first density result.
