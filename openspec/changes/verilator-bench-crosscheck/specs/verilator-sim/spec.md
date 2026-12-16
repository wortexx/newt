# Spec Delta

## ADDED Requirements

### Requirement: Benchmark run target

The Verilator lane SHALL provide one Make target that runs the SHA-3 cycle benchmarks (the warm-cache and the uncached program) on the Verilator model. Each program SHALL have a cycle budget large enough to complete, without overrides. Its results SHALL be in the layout the evaluation scripts read: one directory per program holding that program's full simulation output. The target SHALL fail if any program fails or times out.

#### Scenario: Benchmarks run with no overrides

- **WHEN** the benchmark target is invoked in the `newt-eda` container after the hardware configuration and software build steps
- **THEN** both benchmark programs run to completion within their default cycle budgets, and the evaluation script accepts the output directory without modification

#### Scenario: A failing benchmark fails the target

- **WHEN** a benchmark program reports a digest mismatch, exits non-zero or exceeds its cycle budget
- **THEN** the target exits non-zero after both programs have run, and the output directory still holds every program's log

### Requirement: Benchmark binaries are selectable

The benchmark target SHALL run the freshly built benchmark ELFs by default. It SHALL accept a directory of prebuilt ELFs instead, such as the `elf/` directory of an Xcelium bundle, so the same binaries can be run on both simulators. Changing the ELF directory SHALL NOT rebuild the model.

#### Scenario: Running a bundle's ELFs

- **WHEN** the benchmark target is invoked with its ELF directory set to an extracted Xcelium bundle's `elf/` directory
- **THEN** it runs those ELFs, and the recorded hashes equal the ones in that bundle's MANIFEST

#### Scenario: Missing benchmark ELF

- **WHEN** the selected ELF directory lacks one of the benchmark programs
- **THEN** the target exits non-zero before simulating, naming the missing file

### Requirement: Benchmark results carry their provenance

The benchmark output directory SHALL contain a manifest that records:
- the source commit and whether the working tree was dirty;
- the `Bender.lock` hash;
- the Verilator version;
- the sha256 of every ELF run;
- each program's cycle budget and wall-clock run time.

#### Scenario: Manifest is written

- **WHEN** the benchmark target completes, whether it passes or fails
- **THEN** the output directory contains the manifest with every field above, and the evaluation report generated from that directory prints it as its provenance
