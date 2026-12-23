# Spec Delta

## REMOVED Requirements

### Requirement: Known-answer correctness gate

**Reason**: The gate outlives the thesis, but it moves to the capability that owns the hardware. The accelerator it also covered is removed (ADR-0006).
**Migration**: `keccak-coprocessor` "Known-answer correctness gate" covers the coprocessor with the same vector set. `sha3_kat_mmio` is deleted.

### Requirement: Pinned, reproducible software baselines

**Reason**: The baselines existed to compute the thesis's speedups. The thesis is complete (ADR-0006).
**Migration**: The vendored baselines stay in `sw/` at their recorded revisions, but no requirement governs them any more. The reported figures are frozen at tag `thesis-final`.

### Requirement: Cycle and instruction counts from RTL simulation

**Reason**: These were thesis measurements, and the thesis is complete (ADR-0006).
**Migration**: The frozen `docs/results/sha3-ise.md` keeps them, and tag `thesis-final` reproduces them with `scripts/sha3_eval.py`.

### Requirement: Speedups comparable to the reference paper

**Reason**: This was a thesis result, and the thesis is complete (ADR-0006).
**Migration**: The frozen `docs/results/sha3-evaluation.md` keeps it.

### Requirement: Isolated area of each new block

**Reason**: The per-block area was a thesis measurement that compared two blocks, and one of them is removed (ADR-0006).
**Migration**: The synthesis keep-hierarchy selector for `i_keccak_cvxif` stays, so the coprocessor's area remains visible in every synth report. `rtl-dependencies` still requires that every selector matches.

### Requirement: Rounds-per-cycle design-space sweep

**Reason**: The sweep chose the design point, and the choice is made: R = 1 (ADR-0005). No further sweep is planned.
**Migration**: `iguana_pkg::KeccakRoundsPerCycle` stays 1. CI's unit testbenches and block synthesis still cover every supported R.

### Requirement: Timing and power with a stated measurement stage

**Reason**: This governed the thesis's reported figures. The figures that matter now are post-route timing for tapeout (ADR-0006).
**Migration**: `tapeout-readiness` "Timing is met at a stated system clock period" sets the stage (post-`final` STA). `pnr-flow` "Power reports state their activity assumption" still covers power labels.

### Requirement: Measured ISE-versus-MMIO crossover

**Reason**: The accelerator is removed (ADR-0006).
**Migration**: The frozen `docs/results/sha3-mmio-uncached.md` and `sha3-evaluation.md` keep the crossover.

### Requirement: SoC P&R comparison from legal, like-for-like placements

**Reason**: The comparison was the thesis's measure of the SHA-3 hardware's SoC-level cost (ADR-0006).
**Migration**: `pnr-flow` "Placement is legal before routing" still makes every run's legality a gated check.

### Requirement: SoC-level comparison when the design point changes

**Reason**: The design point is settled (ADR-0005), and the thesis is complete (ADR-0006).
**Migration**: ADR-0005's "Measured Outcome" keeps the R = 6 → R = 1 result.

### Requirement: Earlier design-point figures are kept and dated

**Reason**: The whole report is frozen, so no part of it is regenerated (ADR-0006).
**Migration**: The frozen reports carry a dated banner, and tag `thesis-final` reproduces them.
