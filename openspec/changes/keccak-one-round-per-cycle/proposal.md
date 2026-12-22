# Proposal

## Why

The SoC builds both SHA-3 arms with `iguana_pkg::KeccakRoundsPerCycle = 6`. Task 5.1 of `sha3-cvxif-coprocessor` picked that value with a block-synthesis rule: the largest R that leaves ≥ 20 % slack at 11.0 ns, before any wires. Placed timing has since contradicted the rule twice:

- On the 1.10 die (run `38395368038`), the R = 6 round datapath was the SoC's critical path.
- On current `main` with the public IO ring (reference run `48740858196`, `ee43c26`), `grt` WNS is **−11.67 ns**, against −7.63 ns on the previous ring. The worst path moved from CVA6 into a Keccak CV-X-IF round XOR chain, and `grt` detours its nets to 2–4× their HPWL (`docs/infra-plan.md`, Phase 19 Stage C).

R = 6 chains six rounds of θ ρ π χ ι in one cycle: 7.67 ns of logic and 941,886 µm² as a block, 3.5× the area at R = 1. R = 1 has one round: 2.76 ns and 270,600 µm². For SHA3-256, a block costs 135 cycles at R = 6 (measured). At R = 1 it is expected to cost about 155, since `kperm` takes 20 more cycles. That is about 15 % more cycles. `docs/results/sha3-evaluation.md` already states that area × cycles favours R = 1, and `docs/infra-plan.md` lists "choose R from placed timing" as open work. Moving to R = 1 shrinks the coprocessor by about 0.67 mm² in block synthesis, and the accelerator by about 0.73 mm² (1,004,152 → 273,396 µm², local block run). It also removes the five-round chain from the SoC's timing. That leaves CVA6 as the expected limiter again. The P&R runs then measure whether WNS actually improves.

## What Changes

- **SoC design point R = 6 → R = 1.** `iguana_pkg::KeccakRoundsPerCycle` becomes 1, so `keccak_cvxif` and `keccak_mmio` change together and keep a shared round datapath. `kperm` takes 25 cycles instead of 5, and the MMIO permutation takes 24 cycles instead of 4. The instruction encodings, the register map and the software are unchanged. The RTL already supports every R in {1, 2, 3, 4, 6}, and the unit testbenches already sweep all of them.
- **A new selection rule for R.** The block-synthesis slack rule picked R = 6 and is retired. The new rule picks the R with the smallest standalone block area among the values that meet the 20 % slack floor. The report states this rule and the reason: placed SoC timing showed the multi-round chain becoming the critical path. `scripts/sha3_ppa.py` enforces the rule against `iguana_pkg`, as it does today.
- **Re-measure every R-dependent result at R = 1:**
  - SoC cycle counts, with the message cached and uncached (Xcelium bundle on the restricted VM, then `sha3_eval.py` regenerates `sha3-ise.md` and `sha3-mmio-uncached.md`);
  - the power workloads' per-block pacing (`block-synth.mk` `POWER_ARGS_*`), set from those cycle counts, then block power and energy per byte for both blocks;
  - full-SoC synthesis with both arms (synth lane);
  - SoC P&R with both arms (P&R lane), compared like for like with run `48740858196`. That run was the R = 6 point on the same flow and pad ring, but it cannot be compared like for like, so R = 6 is re-run on the same commit (design D3, task 6.1).
- **No arms-against-reference requote (user decision, 2026-12-22).** The thesis comparison against the SoC without SHA-3 hardware stays the 2026-10 pair (runs `40081935481` / `40177828976`, R = 6, the earlier flow and pad ring). Its artifacts have expired, so the generated report can no longer rebuild that section. Its figures move, dated, into `sha3-evaluation.md`. At R = 1 the arms' SoC cost is reported from SoC synthesis (per-instance area) and from the R = 6 → R = 1 P&R delta, not against a no-arms reference on the current flow.
- **R = 6 results are kept, dated and labelled** as the earlier design point, not as superseded. Their placements were legal. The SoC-level R = 6 → R = 1 delta is itself a thesis result.
- **Chip finishing.** The R = 1 P&R run is a different chip. Its `final` stage and the finishing steps (GDS, seal, minimal DRC, render) run as on every lane run. Phase 19 Stage D (fill, full DRC) moves to the new DEF once this change lands. Stage D's own artifacts are not edited here.

Flow stages touched: **RTL** (one parameter in `hw/iguana_pkg.sv`), **sim** (Xcelium SoC re-measurement; the unit and Verilator SoC lanes run unchanged at the new value), **synth** (block power re-run, synth lane run), **backend** (two P&R lane runs on one commit: both arms at R = 1, and at R = 6), plus the report generators and docs. **CI**: no workflow change. **sw**: no change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `sha3-evaluation`: in "Rounds-per-cycle design-space sweep", the SoC value must be justified by a stated rule that the generator checks against the RTL. The rule now selects the smallest-area R that meets the slack floor. Two requirements are added for when the design point changes. The report compares SoC P&R at the earlier R and the new R on one flow revision. It also keeps the earlier R's figures, dated, as the earlier design point.

## Impact

- **RTL:** `hw/iguana_pkg.sv` (`KeccakRoundsPerCycle` and its comment). `keccak_cvxif.sv`, `keccak_mmio.sv` and `iguana_soc.sv` stay unchanged.
- **Flow and test inputs:** `target/ihp13/yosys/block-synth.mk` (`POWER_ARGS_*` pacing and its comment, usage examples), and the header comments in `hw/coproc/tb/tb_keccak_power.cpp` and `tb_keccak_mmio_power.cpp`.
- **Generators:** `scripts/sha3_ppa.py` (selection rule, an R = 6 → R = 1 SoC section, wording that assumes R = 6 is the largest). `scripts/sha3_eval.py` reads R from `iguana_pkg` already.
- **Docs:** `docs/results/sha3-ppa.md`, `sha3-ise.md` and `sha3-mmio-uncached.md` (regenerated), `docs/results/sha3-evaluation.md`, `hw/coproc/README.md`, `docs/infra-plan.md`, and a new `docs/adr/adr-0005-keccak-one-round-per-cycle.md`. That ADR revises the R choice recorded under ADR-0003's change.
- **Reference branch:** `pnr-reference-no-arms` is not touched.
- **VM time:** one synth lane run and two full P&R runs (each more than 24 h; the R = 6 one because the existing R = 6 result is a four-run chain across an SDC change, task 6.1), plus one Xcelium bundle run on the restricted VM, which the user runs by hand.
- **Risk:** WNS may not improve. Placement noise on this flow is several ns (Stage C: 1.1–4 ns from placement alone). The change reports the measured result either way, and keeps R = 1 for its area even if WNS does not move.
