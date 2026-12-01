# bondpad_70x70 — bonding pad placed outside each IO cell

`sg13g2_io` has no bonding pad. The pad ring places this 70 × 70 µm cell
outside every IO cell with OpenROAD's `place_bondpad`
(`target/ihp13/openroad/src/basilisk_io.tcl`; change `public-io-ring`, design
D4). It is a physical-only cell, so it is not in the netlist and has no Verilog
or Liberty view.

Source: croc (<https://github.com/pulp-platform/croc>) at
`c92505a90902d2f3b3bc95267730178d270d844a` (2026-08-09), `ihp13/pdk/`. That is
the last croc commit with sg13g2 (7-metal) IO cells, before croc moved to
sg13cmos5l. The files are copied byte-for-byte.

| File | SHA-256 |
| --- | --- |
| `lef/bondpad_70x70.lef` | `3a08d296380b6808fffbb8f9ee25b4991198e341f78326f9a9b91fd58f0476f3` |
| `gds/bondpad_70x70.gds` | `e33eb26e835a6cf38b07cd52458d90e1382f49f37361b5671c7b183add43ffec` |

Copyright (c) 2024-2026 ETH Zurich and University of Bologna. Solderpad
Hardware License, Version 0.51 (SPDX `SHL-0.51`), the same licence as this
repository's hardware.
