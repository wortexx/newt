# Spec Delta

## ADDED Requirements

### Requirement: Open-simulator cross-check of the cycle counts

The project SHALL provide a cross-check that compares two benchmark result sets of the same programs, normally the Xcelium results behind the reported figures and a Verilator run. It SHALL produce a report and a pass/fail verdict. Retired-instruction counts SHALL match exactly. Cycle counts SHALL match within a per-point tolerance stated in the report, of at most 5 %.

#### Scenario: Identical programs on both simulators pass

- **WHEN** the cross-check compares the Xcelium results of a bundle with a Verilator run of that bundle's ELFs, and every cycle count lies within the tolerance
- **THEN** it exits 0 and its report lists, for every variant, implementation and message length, both cycle counts, their difference and both instruction counts

#### Scenario: Different instruction counts fail

- **WHEN** any `minstret` value differs between the two result sets
- **THEN** the cross-check exits non-zero and names the variant, implementation and message length, because the two runs did not execute the same program

#### Scenario: Cycle count outside the tolerance fails

- **WHEN** a cycle count differs by more than the stated tolerance
- **THEN** the cross-check exits non-zero and names that point and its relative difference

#### Scenario: Result sets that do not cover the same points are refused

- **WHEN** one result set lacks a variant, implementation or message length present in the other, or reports a digest mismatch
- **THEN** the cross-check exits non-zero without comparing counts, naming what is missing or wrong

### Requirement: Derived figures agree between simulators

The cross-check SHALL recompute the derived figures from each result set with the same method the evaluation report uses: per-block fits, speedups in the reference paper's Table I form, and the ISE-versus-MMIO crossover. It SHALL report them side by side. Each speedup averaged over the variants SHALL agree within a stated tolerance of at most 2 %. Each crossover SHALL fall in the same measured bracket.

#### Scenario: Headline speedups compared

- **WHEN** both result sets contain the warm-cache benchmark
- **THEN** the report gives each ISE-over-baseline speedup, averaged over the four variants, for short and long inputs from both result sets, and the cross-check fails if any pair differs by more than the stated tolerance

#### Scenario: Crossover compared

- **WHEN** both result sets contain the uncached benchmark
- **THEN** the report gives each ISE-versus-MMIO crossover from both result sets, and the cross-check fails if a crossover falls between different measured points in the two sets

#### Scenario: Cache regimes evaluated separately

- **WHEN** the inputs contain both warm-cache and uncached results
- **THEN** each regime is compared only with the same regime from the other result set
