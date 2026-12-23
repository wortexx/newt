# Tapeout readiness

The project's goal is a chip that IHP can fabricate: the Basilisk SoC with the
CV-X-IF Keccak coprocessor
([ADR-0006](adr/adr-0006-fabricable-chip-coprocessor-only.md)). This page
records whether a P&R run meets that goal, and what is still open.

**Current status (2026-12-23): there is no tapeout candidate.**

## Criteria

The authoritative definition is the `tapeout-readiness` spec
([change `refocus-on-fabricable-chip`](../openspec/changes/refocus-on-fabricable-chip/specs/tapeout-readiness/spec.md)).
A run is a candidate only when all five criteria are met:

| Criterion | Met when |
|---|---|
| timing | After `final`, setup is met at the slow corner and hold at the fast corner, in every path group, at the system clock period. That period is set once, in `basilisk.sdc` (`TCK_SYS`), and every timing exception carries a comment giving its reason. |
| routing | `drt` ends with 0 violations, the antenna check reports 0 nets and 0 pins, and `final` completes. |
| drc | Every part of full DRC finishes on the filled GDS (no part times out), and nothing is left unwaived. |
| function | The run's commit passes the fast lane's `sim-soc` and `sim-unit`. |
| retention | The run's GDS and reports are assets of a GitHub release. |

## Check a run

```bash
gh run download <run> -n pnr-reports -D ../pnr-artifacts/<run>/pnr-reports
python3 scripts/tapeout_check.py --pnr ../pnr-artifacts/<run>/pnr-reports \
    --run-id <run> [--signoff <signoff output>] [--release tapeout-<n>]
```

The check reads the run's `save/pnr_status.log`, the `final` stage's
`basilisk.final.timing.rpt`, `basilisk.sdc`, and the signoff lane's
`drc-full/parts.tsv` and `drc-summary.txt`. For the function and retention
criteria it queries GitHub (`--offline` skips them). It re-runs nothing, and
exits 0 only for a candidate.

## Latest run checked

Run `51096248599` (`07990b4`, 2026-12-23). It predates the MMIO arm's removal,
so it is **not** a run of the current SoC. The next P&R run on the
coprocessor-only SoC replaces it here.

| Criterion | Result | Detail |
|---|---|---|
| timing | not evaluated | `final` did not run. The SDC check flags 8 exceptions without a reason (below). |
| routing | failed | `drt` converged to 0 violations in 28 iterations, but zipping its checkpoint hit a full disk. So `drt` is `failed`, no antenna count was taken, and `final` was skipped. |
| drc | not evaluated | No full DRC has run on this run's GDS (there is none). |
| function | not evaluated | Checked offline. The fast lane passed on PR #135, which was squash-merged as `07990b4`. |
| retention | not evaluated | No release. |

## Known gaps

The open work towards a candidate. `docs/infra-plan.md` Phase 20 tracks it.

1. **Setup timing.** `grt` WNS is −10.59 ns at the 11.0 ns period (run
   `51096248599`). The worst path is CVA6's D-cache write buffer to a
   performance counter. The period has to be relaxed, and is not chosen yet.
2. **Hold on the Hyperbus outputs.** At `grt`, `clk_sys` hold slack is
   −6.49 ns, from `hyper_rwds_oe_o_0__reg` to the RWDS pad's `c2p`, against a
   7.70 ns output delay derived from `TCK_SYS`. `clk_hyp_rwdsi` hold is
   −1.70 ns.
3. **Stage timing used ideal clocks.** `pnr_load` reads only `basilisk.sdc`,
   so every stage after `cts` reports with ideal clocks ("clock network delay
   (ideal)" in `basilisk.grt.rpt`). Items 1 and 2 therefore leave out the built
   clock tree. Since this change, the `final` report re-applies
   `basilisk_postcts.sdc`; whether the earlier stages should too is open.
4. **`final` has never run on the current flow.** The disk that stopped run
   `51096248599` has been cleaned (2026-12-23), and the P&R lane now deletes
   restored checkpoints after each run.
5. **No full DRC on any routed GDS.** Fill and full DRC
   (`fill-and-signoff-drc`) have run only on the earlier reference GDS.
6. **Undocumented timing exceptions** in `basilisk.sdc`, at lines 222–223
   (`jtag_trst_ni`), 458 and 464 (Hyperbus DDR mux), and 486–491 (the
   `Hyper90degCS`/`Hyper90degClkGate` multicycles). Each needs a comment
   giving its reason.
7. **Slow-corner approximations.**
   - The pinned `sg13g2_io` views have no slow corner, so the slow corner uses
     the typical I/O library, and setup through the pads is optimistic.
   - The Hyperbus delay lines' assigned delays exist only for `tt` and `ff`.
     At `slow` they come from the delay line's `max.lib`, which is a nominal
     25 °C / 1.2 V guess.
8. **Extraction rules.** The OpenRCX rules come from OpenROAD-flow-scripts
   (2023-12), and their fit to the pinned PDK's metal stack is unchecked.
   Compare the first `final` report's WNS with that run's `grt` WNS. The file
   is fetched at a pinned commit with its SHA-256 (`make rcx-rules`, in
   `target/ihp13/openroad/openroad.mk`), not committed, because ORFS's
   `ihp-sg13g2` platform has no licence file of its own. croc ships with
   extraction commented out and reports from `estimate_parasitics
   -global_routing`.

## Recording a candidate

When the check reports `tapeout candidate: yes`:

1. Create the release `tapeout-<n>` on the run's commit. Attach the filled GDS
   (`basilisk.filled.gds.gz` from the signoff run), the signoff summary, and
   the run's `pnr-reports` zip. Release assets do not expire, and a filled GDS
   fits the 2 GB asset limit. Pushing the `tapeout-<n>` tag starts a P&R run of
   that commit (`pnr.yml` triggers on `tapeout-*` tags only). That reruns the
   candidate from its tag, and its outcome should match the candidate run.
2. Re-run the check with `--release tapeout-<n>`, and confirm that retention is
   met.
3. Replace "Latest run checked" above with the candidate: its run, commit,
   period, signoff run, release, and the check's table.
