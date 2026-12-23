# Spec Delta

## REMOVED Requirements

### Requirement: Address window and register interface

**Reason**: The MMIO accelerator existed only as the thesis's comparison arm for the instruction extension. The thesis is complete, and the chip carries only the CV-X-IF coprocessor (ADR-0006).
**Migration**: None in the SoC. The external AXI region at `0x5000_0000` is no longer mapped, so an access to it gets the interconnect's error response. The design is kept at tag `thesis-final`.

### Requirement: Functional equivalence with the instruction extension

**Reason**: Removed with the accelerator (ADR-0006).
**Migration**: The coprocessor's digests are still checked against the NIST vectors, by `keccak-coprocessor`'s "Known-answer correctness gate".

### Requirement: CPU-driven and DMA-driven operation

**Reason**: Removed with the accelerator (ADR-0006).
**Migration**: None. Software hashes with the coprocessor's instructions.

### Requirement: Coexistence with the instruction extension

**Reason**: Only one Keccak block remains in the SoC (ADR-0006).
**Migration**: None.
