# Spec Delta

## ADDED Requirements

### Requirement: Known-answer correctness gate

The project SHALL provide a known-answer test program that hashes NIST SHA-3 test-vector messages for SHA3-224, SHA3-256, SHA3-384 and SHA3-512 with the coprocessor's instructions, on both the round-by-round (`shatr`) and the full-permutation (`kperm`) paths. The program SHALL compare every computed digest with the expected value. It SHALL exit non-zero on the first mismatch, naming the variant, the path and the vector.

#### Scenario: The coprocessor passes the vectors

- **WHEN** the known-answer program runs on an SoC simulation lane against the SoC with the coprocessor connected
- **THEN** it reports `PASS` for every variant on both paths

#### Scenario: A wrong digest fails loudly

- **WHEN** the coprocessor produces a digest that differs from the expected value for any vector
- **THEN** the program exits non-zero, its UART log names the variant, the path and the vector index, and the lane reports `FAIL`

### Requirement: Known-answer vectors cover the padding edges

The known-answer program's vector set SHALL include the empty message, at least one message whose length is not a multiple of 8 bytes, and messages exactly at, one byte below and one byte above each variant's rate. It SHALL also include a subset of the NIST long-message vectors, sized so that the full set completes on the Xcelium lane within its configured timeout.

#### Scenario: Rate-boundary messages are present

- **WHEN** the vector set for SHA3-256 (rate 136 bytes) is listed
- **THEN** it contains messages of 135, 136 and 137 bytes, the empty message, and a message whose length is not a multiple of 8

#### Scenario: Long vectors fit the lane

- **WHEN** the full known-answer program runs on the Xcelium lane
- **THEN** it finishes within the lane's configured simulation timeout

## MODIFIED Requirements

### Requirement: Documented operating constraint for interrupted sequences

Because CVA6's CV-X-IF implementation provides no kill signal for an instruction already offloaded, the extension's guarantees SHALL be stated as holding only for code that executes coprocessor instructions with interrupts disabled and with no older instruction able to raise a synchronous exception after a coprocessor instruction has been offloaded. The project SHALL document this constraint. It SHALL also provide a directed test that shows what happens when the constraint is violated, rather than leaving that behaviour undetermined. Every program in the repository that executes coprocessor instructions SHALL run under the constraint, except that directed test.

#### Scenario: Constraint is characterised, not assumed

- **WHEN** the directed test runs a coprocessor sequence and a timer interrupt is taken in the middle of it
- **THEN** the test's output records whether any coprocessor instruction was applied more than once or applied while flushed, and that result is stated in the project's documentation of the constraint

#### Scenario: Benchmarks run under the constraint

- **WHEN** any known-answer, smoke or benchmark program in the repository executes coprocessor instructions
- **THEN** machine interrupts are disabled for the duration of each coprocessor sequence
