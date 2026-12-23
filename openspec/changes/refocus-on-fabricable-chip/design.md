# Design

## Context

- **The last thesis commit is `34b8f12`** (#136, which archived `keccak-one-round-per-cycle`). It is the last commit with both SHA-3 arms, R = 1, and every report in `docs/results/` as generated.
- **What the MMIO arm touches.**
  - RTL and SoC:
    - `keccak_mmio.sv` is in `Bender.yml`.
    - `iguana_soc.sv` instantiates it on `axi_ext_slv_req/rsp[AxiOutKeccakIdx]`.
    - `iguana_pkg.sv` maps it as Cheshire's only external AXI subordinate (`AxiExtNumSlv = 1`, `0x5000_0000`–`0x5000_1000`).
  - Tests and software:
    - Unit testbenches, wired through `hw/coproc/coproc.mk` and `ci.yml`'s `sim-unit`/`synth-coproc` lists.
    - `sw/include/keccak_mmio.h`, the `SHA3_IMPL_MMIO_*` back-ends in `sw/lib/sha3.c`/`sha3.h`, and `sha3_kat_mmio`. `sha3_bench*` and `sha3_kat_sw` use `SHA3_FIRST_MMIO` as a loop bound.
  - Flow configuration:
    - the `*/i_keccak_mmio` keep-hierarchy selector in `project-synth.mk`;
    - a route patch for one `i_keccak_mmio` net, specific to the R = 6 layout;
    - a module outline in `artistic/newt.toml`;
    - block-synth entries.
- **Timing set-up today.**
  - `init_tech.tcl` defines only the `tt` and `ff` corners.
  - `final.tcl` checks placement, writes the DEF and renders an image, but reports no timing.
  - `basilisk.sdc` sets `TCK_SYS 11.0`, and the Hyperbus delays are derived from it, partly through `fmod`.
  - In the pinned PDK views, the standard cells and SRAMs have `slow_1p08V_125C` libraries, but `sg13g2_io` has only `typ` and `fast`.
  - The repository has no OpenRCX rules file.
- **Retention.** P&R artifacts are kept for 30 days and Blob checkpoints for about 30 days. Nothing retains a GDS longer.
- **The runner's disk.** `restore-checkpoints` writes `/home/newt/pnr-restore/<run>` and never deletes it. About 40 copies (50 GB) filled the 123 GB root disk during `51096248599`'s `drt` checkpoint zip.

## Goals / Non-Goals

**Goals:**

- The SoC carries the coprocessor only, and the fast lane proves it still boots and hashes correctly.
- The thesis record stays readable and reproducible at one tag. Nothing on `main` claims to regenerate it.
- "Fabricable" is a check that can be run, not a sentence. Today's runs fail it with stated reasons.

**Non-Goals:**

- Closing timing or DRC, or choosing the relaxed clock period. These are later changes measured against `tapeout-readiness`. This change keeps `TCK_SYS 11.0`.
- Shrinking the die. The core and ring stay as `pad-ring` defines them. The freed area lowers utilisation, which helps routing.
- LVS, gate-level simulation of the routed netlist, and IR-drop analysis. These are candidates for later criteria, not part of this definition.
- Changing `fill-and-signoff-drc`'s own acceptance. It keeps "zero unwaived items is a target". Readiness is where zero becomes required.

## Decisions

### D1. Freeze by tag, then delete from `main`

Tag `ee43c26` as `thesis-final` (annotated, pushed; first set on `34b8f12` and moved by user decision, task 1.1). Banners in the frozen docs point to it. `scripts/sha3_eval.py` and `scripts/sha3_ppa.py` are deleted from `main`: running them on the coprocessor-only SoC would quietly rewrite the frozen reports with different numbers, or fail on missing MMIO inputs. The coprocessor's block synthesis and power targets stay, since they still measure a block the chip carries.

*Alternatives:*

- Keep the generators and strip their MMIO paths. Rejected: the frozen reports would then no longer be reproducible from `main`, while appearing to be.
- Move the docs to `docs/thesis/`. Rejected: it breaks every link from the ADRs, the archived changes and the thesis text, for no gain over a banner.

### D2. Remove the external AXI subordinate, not just the instance

Set `AxiExtNumSlv = 0` and `AxiExtNumRules = 0`, and drop the `AxiOutKeccak*` constants. Cheshire's own default configuration has no external subordinate, so this is a supported set-up. It also leaves no mapped region that would return OKAY with nothing behind it. `iguana_soc.sv` keeps its `axi_ext_slv_*` arrays only if Cheshire's ports still need them sized (`[-1:0]` with zero subordinates). Lint and `sim-soc` decide which. *Alternative:* keep the region with an error slave. Rejected, because it adds a block to say "nothing here".

### D3. The readiness check reads downloaded outputs and asks GitHub only for the functional criterion

`scripts/tapeout_check.py --pnr DIR [--signoff DIR] [--release TAG]` reads:

- `pnr_status.log`: the stage outcomes, `drt-violations` and the antenna rows;
- the `final` stage's post-route timing report;
- `basilisk.sdc`: the period, and exceptions without a reason;
- the signoff summary from `fill-and-signoff-drc`.

For the functional criterion, it reads the commit from the run's inputs and queries that commit's `ci.yml` check runs with `gh`. With `--offline`, that criterion is reported as not evaluated. For retention, it checks that the release holds the GDS and the report bundle. Each criterion is one function that returns `met`/`failed`/`not evaluated` with its figures. The command prints one table, and `docs/tapeout.md` copies it by hand together with the run IDs.

*Alternatives:*

- A CI job that runs the check. Deferred: candidates are rare, and the check needs the downloaded artifacts.
- Re-run STA in the check. Rejected by the spec, since the check must not re-run flow stages.

### D4. Post-route timing with OpenRCX and a third corner

- `init_tech.tcl` adds a `slow` corner only when `pnr_signoff_corners` is set, and only `final.tcl` sets it. No repair or report command in the flow names a corner, so a third corner everywhere would change what every stage repairs. The slow corner loads the stdcell and SRAM `slow_1p08V_125C` libraries, the delay line's `max.lib`, and `sg13g2_io`'s `typ` library, with a logged substitution (spec "A slow view is missing").
- `final.tcl` re-applies `basilisk_postcts.sdc`, because `pnr_load` reads only `basilisk.sdc`, so every stage after `cts` reports with ideal clocks. It then runs `extract_parasitics` with an OpenRCX rules file for SG13G2 and writes `basilisk.final.timing.rpt`:
  - per corner, WNS and TNS from `sta::worst_slack_scene` and `sta::total_negative_slack_scene_cmd` (this OpenSTA's `report_wns`/`report_tns` take no corner);
  - per path group, `report_checks -scenes` with the worst slack and full path. This OpenSTA has no per-group TNS command.

  It also writes a `final-timing` status row. The stage budget rises from 1 h to 4 h for the extraction.
- The rules file comes from OpenROAD-flow-scripts' `ihp-sg13g2` platform at a pinned commit. It is fetched by `make rcx-rules` (run by `run-pnr`) and checked by SHA-256, not committed: that platform directory has no licence file of its own, so the repository does not redistribute it. This follows croc's PDK manifest pattern (pinned source, revision and digest per file); croc itself leaves extraction commented out. Extraction runs after the DEF and the final checkpoint, because `extract_parasitics` removes metal patches from the database, as croc's `05_finishing.tcl` warns. When it is missing or extraction fails, `final` still writes the DEF, and the status row says `not computed`.

*Alternative:* `estimate_parasitics -global_routing` after `drt`. Rejected: it is an estimate, which is what this criterion exists to rule out.

### D5. Durable retention through a GitHub release

A candidate gets a release, tagged `tapeout-<n>`, with the filled GDS, the signoff summary and the run's `pnr-reports` zip as assets. Release assets do not expire, a filled GDS fits the 2 GB asset limit, and no Azure resource changes. *Alternative:* a Blob container without lifecycle expiry. Rejected for now: it needs a Bicep change, a new access path and a cost line, for files that are rarely written.

### D6. Restore cleanup as an always-run step on the VM

A final `if: always()` step on the self-hosted runner, after `upload-checkpoints`, deletes `${PNR_RESTORE_HOST_DIR}/${RESUME_RUN}` when a resume was requested, and logs `df -h` of the work file system before the flow and after cleanup. *Alternative:* `rm -rf` at the start of the next restore. Rejected, because a run that resumes nothing would still inherit the leftovers.

### D7. Retired capabilities are deleted on archive

Removing every requirement leaves `openspec/specs/sha3-evaluation/` and `keccak-mmio-accelerator/` with nothing in them. The archive step deletes both directories in the same commit. The archived change keeps the REMOVED deltas, with their reasons and migrations, as the record.

### D8. One ADR for both decisions

ADR-0006 records the goal change and the arm's removal together. The arm was removed *because* the goal changed, and splitting them would leave each ADR citing the other for its reason. ADR-0003 and ADR-0005 get a status line pointing to ADR-0006, and their bodies stay.

## Risks / Trade-offs

- **[Cheshire with zero external subordinates]** The fork may never have been built with `AxiExtNumSlv = 0` together with `iguana_soc`'s array declarations. → Lint plus Verilator `sim-soc` (`helloworld`, `sha3_smoke`) are the gate. If the zero-width arrays fail, keep the arrays and tie off one unmapped port.
- **[OpenRCX rules file]** The pinned ORFS rules may not match the pinned PDK's metal stack. → The `final-timing` row records the rules file's source. The first candidate run compares extracted against `grt`-estimated WNS, and a large unexplained gap blocks the candidate.
- **[Slow corner runtime]** A third corner adds STA memory and time to every stage that loads the tech. → Only `final` reports on it, and repair stays on `tt`. Peak memory is checked on the first lane run after merge.
- **[I/O typical view at the slow corner]** Setup through the pads is optimistic at `slow`. → The substitution is logged, and `docs/tapeout.md` lists it as a known limitation until IHP ships a slow `sg13g2_io` view.
- **[All SoC figures go stale]** Every synth/P&R number recorded so far includes `keccak_mmio`. → The frozen docs say so. The first synth lane run after merge re-baselines the SoC (task 7.2).
- **[Frozen docs drift into looking current]** → Every banner names the tag and the date, and `README.md` links the thesis record under its own heading.

## Migration Plan

1. Tag `thesis-final` on `ee43c26` (the R = 6 design point of every frozen report) before any removal lands.
2. One PR: removal, the specs, the docs, the readiness check, the corner and the timing report, and the lane cleanup. The fast lane is the merge gate.
3. After merge: one synth lane run re-baselines the SoC. P&R runs that aim at a candidate are separate changes.

Rollback: revert the PR. The tag keeps the thesis state either way.

## Open Questions

- *Settled by task 5.2:* ORFS `7747f88f70da`, fetched and digest-checked rather than vendored (D4).
