# sg13g2_io — IHP's public IO cell library (vendored views)

The chip's pad ring (`target/ihp13/src/mc_pad.sv`) uses these cells
(change `public-io-ring`, design D3). This directory holds the small views the
flow reads at synthesis, simulation and P&R. The 71 MB GDS is not committed.
`make drc-tech` (`target/ihp13/klayout/scripts/fetch_klayout_tech.sh`) fetches
it at the same commit into `target/ihp13/klayout/klayout-tech/`, and fails if
any file here differs from its upstream counterpart.

Source: [IHP-Open-PDK](https://github.com/IHP-GmbH/IHP-Open-PDK) at
`e73adb4045731ddec21634146d536380057f6a26` (2026-11-10), the commit Stage B
pins for the KLayout tech (`IHP_KLAYOUT_REV` in `target/ihp13/klayout/klayout.mk`).
Upstream directory: `ihp-sg13g2/libs.ref/sg13g2_io/`. The files are copied
byte-for-byte; do not edit them.

| File | SHA-256 |
| --- | --- |
| `lef/sg13g2_io.lef` | `1100f050cd477b0db6072e1b2b53ee1e13d7e5473e7b5d20f27534cc27806320` |
| `lib/sg13g2_io_typ_1p2V_3p3V_25C.lib` | `85d56d20c9295dcd62ad8f90fdeb699e96d34174835c71cf157ad5171624eb09` |
| `lib/sg13g2_io_fast_1p32V_3p6V_m40C.lib` | `3a960b8338343f631d7f154988ac4d6a09216dcc5b19de91f1844b7965138181` |
| `verilog/sg13g2_io.v` | `94a4573f6b79187753ba74e9ee8babe0a64eaf0d5b4a4e40df162639e144f3ae` |

The flow uses the corners `typ_1p2V_3p3V_25C` (OpenROAD `tt`, Yosys) and
`fast_1p32V_3p6V_m40C` (OpenROAD `ff`). The library has no 3.3 V fast
corner, and croc made the same choice.

Copyright 2024 IHP PDK Authors. Licensed under the Apache License, Version 2.0
(<https://www.apache.org/licenses/LICENSE-2.0>), as stated in each file's
header.

To move the pin, change `IHP_KLAYOUT_REV`, copy the four files again from the
new commit, update the table above, and re-run synthesis. These files are
synth cache-key inputs.
