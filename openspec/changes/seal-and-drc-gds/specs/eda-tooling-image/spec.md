# Spec Delta

## ADDED Requirements

### Requirement: KLayout Python package matches the KLayout binary

The image SHALL provide the `klayout` Python package for the system `python3`, at the same version as the KLayout binary on `PATH`, so a script run by `python3` can import `klayout.db` and then start the `klayout` binary for the same layout.

#### Scenario: Versions agree

- **WHEN** the image's smoke test runs
- **THEN** `python3 -c "import klayout; print(klayout.__version__)"` prints the same version as `klayout -v` reports

#### Scenario: Python reads a GDS

- **WHEN** a `python3` script in the image imports `klayout.db` and reads a GDS
- **THEN** it reads the GDS's top cell names without starting the `klayout` binary or needing a display
