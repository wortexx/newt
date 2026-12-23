---
title: "ADR-0006: Aim for a fabricable chip with the Keccak coprocessor only"
status: "Accepted"
date: "2026-12-23"
authors: "Sergii Bidnyi"
tags: ["architecture", "decision", "keccak", "mmio", "tapeout", "scope"]
supersedes: ""
superseded_by: ""
---

## Status

**Accepted** on 2026-12-23. It ends the thesis scope that
[ADR-0003](adr-0003-sha3-via-cvxif.md) set: the MMIO comparison arm is
removed, and the project goal becomes a chip that can be fabricated. The work
is tracked in OpenSpec change
[`refocus-on-fabricable-chip`](../../openspec/changes/refocus-on-fabricable-chip/).

## Context

ADR-0003 put two SHA-3 arms in the SoC:

- the CV-X-IF coprocessor (`keccak_cvxif`), the thesis's subject;
- the MMIO accelerator (`keccak_mmio`), a comparison arm. It answered one
  question: where an instruction extension beats a bus accelerator.

The thesis is complete. Its last open question, whether one round per cycle
moves the critical path out of the SHA-3 blocks, was answered on
2026-12-23 by run `51096248599` (ADR-0005, "Measured Outcome"). The results
are tagged `thesis-final` at commit `ee43c26`: both arms at R = 6 with the public IO ring,
the design point of reference run `48740858196` and of every frozen report.
The later R = 1 change is recorded in ADR-0005.

Several pieces of the repository existed only for that comparison:

- the accelerator (273,396 µm² in block synthesis at R = 1, 278,908 µm² as an
  instance in SoC synthesis run `51061982290`) and its external AXI region;
- its unit testbenches, power harness, software driver and test;
- the `sha3-evaluation` spec and two report generators.

Nothing in the repository says what a fabricable chip requires. The best
current run fails on three counts:

- setup timing: −10.59 ns at `grt` against 11.0 ns;
- hold timing: −6.49 ns on a Hyperbus output constraint;
- its `final` stage never ran.

## Decision

**The project's goal is a fabricable chip: the Basilisk SoC with the CV-X-IF
Keccak coprocessor, at R = 1, and nothing else added.**

- The MMIO accelerator is removed from the RTL, the software, the flow
  configuration and CI. The external AXI subordinate region goes with it.
- The thesis record is frozen at tag `thesis-final`. The docs keep a dated
  banner, and the report generators leave `main`.
- "Fabricable" is defined in the new `tapeout-readiness` spec, which
  `scripts/tapeout_check.py` checks for a named run. A run is a tapeout
  candidate only if all of these hold:
  - setup is met at the slow corner and hold at the fast corner, after
    `final`, at a stated clock period;
  - detailed routing converged and the antenna check is clean;
  - every part of full signoff DRC finished on the filled GDS, with nothing
    unwaived;
  - the commit passes the fast lane;
  - its outputs are retained as a GitHub release.

## Consequences

### Positive

- **POS-001**: About 0.28 mm² less logic to place and route in the same die,
  so utilisation drops and the routing headroom grows.
- **POS-002**: One Keccak block to verify, constrain and sign off. The
  external AXI port is unused again, as in Cheshire's default configuration.
- **POS-003**: "Fabricable" becomes a check with named criteria, and every
  run can be measured against it.

### Negative

- **NEG-001**: Every SoC-level synthesis and P&R figure on record includes
  the accelerator. None of them describes the new SoC until the next synth
  and P&R runs re-baseline it.
- **NEG-002**: The thesis's ISE-vs-MMIO results can no longer be reproduced
  from `main`, only from the tag.
- **NEG-003**: The readiness definition makes visible how far the chip is
  from tapeout. Timing closure at a relaxed period, the Hyperbus I/O
  constraints, a completed `final` stage and full DRC are all open.

## Alternatives Considered

### Keep the accelerator behind a parameter

- **ALT-001**: **Description**: Add an `iguana_pkg` switch that leaves the
  accelerator out of the chip, but keeps it buildable for comparisons.
- **ALT-001**: **Rejection Reason**: It keeps code, tests and CI paths that no
  goal uses, plus a configuration that nobody exercises, which would rot. The
  tag already preserves the comparison.

### Keep the accelerator in the chip

- **ALT-002**: **Description**: Fabricate both arms, as the thesis built them.
- **ALT-002**: **Rejection Reason**: It costs area and a bus port for a block
  with no use beyond the comparison, and it adds a second block to sign off.

### Delete the thesis material

- **ALT-003**: **Description**: Remove the reports, the plan and the
  evaluation spec, and leave history to git.
- **ALT-003**: **Rejection Reason**: The thesis text cites these documents and
  the ADRs link them. A banner and a tag keep them readable at no cost.

## Implementation Notes

- **IMP-001**: The tag `thesis-final` is on `ee43c26`, created before the
  removal lands.
- **IMP-002**: `sha3-evaluation` and `keccak-mmio-accelerator` are retired by
  REMOVED deltas. Their directories are deleted when the change is archived,
  and the known-answer gate moves to `keccak-coprocessor`.
- **IMP-003**: Reversal: restore the arm from the tag and re-add the spec.
  That needs a superseding ADR and a new SoC baseline.

## References

- **REF-001**: [ADR-0003](adr-0003-sha3-via-cvxif.md): the ISE and the
  comparison arm.
- **REF-002**: [ADR-0005](adr-0005-keccak-one-round-per-cycle.md): R = 1 and
  run `51096248599`.
- **REF-003**: [`docs/tapeout.md`](../tapeout.md): the readiness criteria and
  the current status.
- **REF-004**:
  [`openspec/changes/refocus-on-fabricable-chip/`](../../openspec/changes/refocus-on-fabricable-chip/)
  (design D1–D8).
