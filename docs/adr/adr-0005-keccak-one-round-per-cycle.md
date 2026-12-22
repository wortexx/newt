---
title: "ADR-0005: Build both Keccak arms at one round per cycle (R = 1)"
status: "Accepted"
date: "2026-12-22"
authors: "Sergii Bidnyi (thesis author)"
tags: ["architecture", "decision", "keccak", "sha3", "ppa", "timing", "thesis-scope"]
supersedes: ""
superseded_by: ""
---

## Status

**Accepted** on 2026-12-22. It revises the SoC's rounds-per-cycle value, the
synthesis-time knob that [ADR-0003](adr-0003-sha3-via-cvxif.md) gives `kperm`.
Task 5.1 of
[`sha3-cvxif-coprocessor`](../../openspec/changes/archive/2026-10-05-sha3-cvxif-coprocessor/)
chose that value with a task-level rule, not an ADR. The work is tracked in
OpenSpec change
[`keccak-one-round-per-cycle`](../../openspec/changes/keccak-one-round-per-cycle/).

## Context

`iguana_pkg::KeccakRoundsPerCycle` sets how many Keccak-f rounds `kperm`
chains per cycle. The CV-X-IF coprocessor and the MMIO accelerator share the
value, and with it one round datapath. Task 5.1 picked **R = 6**. Its rule was
the largest R whose standalone block keeps ≥ 20 % slack at the 11.0 ns
constraint, measured in block synthesis before any wires. Every R qualified,
so the rule picked the largest.

Block synthesis of `keccak_cvxif` (`docs/results/sha3-ppa.md`):

| R | area (µm²) | critical path (ns) | `kperm` cycles |
|---:|---:|---:|---:|
| 1 | 270,600 | 2.76 | 25 |
| 6 | 941,886 | 7.67 | 5 |

`keccak_mmio` goes from 1,004,152 µm² at R = 6 to 273,396 µm² at R = 1.

Placed timing has contradicted the rule twice:

- On the 1.10 die (run `38395368038`, 2026-10-16), the R = 6 round datapath
  was the SoC's critical path after `grt`.
- On the public IO ring (run `48740858196`, `ee43c26`, 2026-12-11), `grt` WNS
  is −11.67 ns, against −7.63 ns on the previous ring. The worst path moved
  from CVA6's D-cache write buffer to a Keccak CV-X-IF round XOR chain, whose
  nets `grt` routes at 2–4× their HPWL (`docs/infra-plan.md`, Phase 19
  Stage C).

The block's 3.19 ns of pre-placement slack at R = 6 therefore was not free
speed. In this flow, a long, wide combinational chain also spreads its
placement and congests its routing.

## Decision

**Both arms are built at R = 1. The selection rule becomes: among the R that
keep ≥ 20 % block slack at 11.0 ns, the one with the smallest block area.**
`scripts/sha3_ppa.py` applies the rule and fails if `iguana_pkg` disagrees.
Both arms change together, so the ISE-vs-MMIO comparison still isolates the
integration path, not a datapath difference.

## Consequences

### Positive

- **POS-001**: About 0.67 mm² less coprocessor and 0.73 mm² less accelerator
  in block synthesis, about 3.5× smaller each.
- **POS-002**: The round logic between registers falls from 7.67 ns to
  2.76 ns, so the SHA-3 blocks should no longer set the SoC's worst path.
  CVA6's own paths are expected to set it again.
- **POS-003**: Less cell area to place and less wire to route around the
  blocks, which lowers congestion in the region Stage C found detoured.
- **POS-004**: Area × cycles per SHA3-256 block favours R = 1 (about 155
  cycles against 135, for 3.5× less area). The evaluation already noted that.

### Negative

- **NEG-001**: `kperm` takes 25 cycles instead of 5, and the MMIO permutation
  24 instead of 4. Every ISE speedup and the ISE-vs-MMIO crossover shift, and
  they are re-measured.
- **NEG-002**: Every R-dependent thesis figure has to be re-measured: SoC
  cycle counts, power-workload pacing, block power and energy, SoC synthesis
  and P&R. That takes several VM runs of more than 24 h each.
- **NEG-003**: WNS may not improve measurably. Placement alone has moved WNS
  by 1–4 ns on this flow, so one pair of runs cannot separate the cause. The
  attributable effect is where the worst path lies.

## Alternatives Considered

### Keep R = 6

- **ALT-001**: **Description**: Keep the thesis figures as measured, and
  quote the SHA-3 critical path as a caveat.
- **ALT-001**: **Rejection Reason**: The design point would set the SoC's
  timing and cost 3.5× the area for a 13 % per-block cycle gain. The thesis
  would then report a configuration its own data argues against.

### An intermediate R (2, 3 or 4)

- **ALT-002**: **Description**: Choose R from placed timing among 2–4, the
  open follow-up in `docs/infra-plan.md`.
- **ALT-002**: **Rejection Reason**: Each point costs a full SoC P&R run.
  `kperm`'s share of a block is small (17 `kxor` and core overhead dominate),
  so the cycle gain from R > 1 is a few percent. R = 1 is the end of the
  range that gives the clearest area and timing result.

### Different R per arm

- **ALT-003**: **Description**: Move only the coprocessor to R = 1, and keep
  the accelerator at R = 6.
- **ALT-003**: **Rejection Reason**: It breaks the comparison's premise that
  both arms share one datapath (ADR-0003, comparison arm). It also leaves the
  larger block in the SoC.

## Implementation Notes

- **IMP-001**: `hw/iguana_pkg.sv` sets `KeccakRoundsPerCycle = 1`. The RTL
  and the unit testbenches already support every R in {1, 2, 3, 4, 6}.
- **IMP-002**: The R = 6 results stay in the reports as the dated earlier
  design point, not as superseded. Their placements were legal.
- **IMP-003**: Reversal: set the parameter back to 6 and restore the
  "largest eligible R" rule. That needs a superseding ADR and the same
  re-measurement.

## Measured Outcome

To be filled from the R = 6 against R = 1 SoC P&R comparison
(`keccak-one-round-per-cycle` task 6.3): WNS/TNS at `grt` and where the worst
path lies for each, `grt` overflow and wirelength, and both arms' instance
areas in SoC synthesis.

## References

- **REF-001**: [ADR-0003](adr-0003-sha3-via-cvxif.md): the ISE, the
  comparison arm, and the rounds-per-cycle knob.
- **REF-002**: [`docs/results/sha3-ppa.md`](../results/sha3-ppa.md): the R
  sweep and the selection rule as generated.
- **REF-003**: [`docs/infra-plan.md`](../infra-plan.md): Phase 19 Stage C (run
  `48740858196`) and the "choose R from placed timing" follow-up.
- **REF-004**:
  [`openspec/changes/keccak-one-round-per-cycle/`](../../openspec/changes/keccak-one-round-per-cycle/)
  (design D1–D7).
