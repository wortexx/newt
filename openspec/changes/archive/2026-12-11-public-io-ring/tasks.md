# Tasks

**Cost legend:**

- **[edit]**: plain editing, no EDA tools.
- **[eda]**: needs `newt-eda` locally; seconds to minutes.
- **[long]**: a long local run, hours.
- **[lane]**: a CI lane run on the VM. Synth is about 3 h, P&R about 12–24 h, finishing about 2.5 h.

The cheap gates come first. Lint, unit and SoC simulation, and the OpenROAD tech load all run before any synthesis. Synthesis and a floorplan-only P&R run (`stop_after=floorplan`) catch pad-ring errors about 3.5 h in. The full reference run comes last. The comparison baseline is run `45365266924`.

## 1. Library import

- [x] 1.1 **[edit]** Copy `sg13g2_io.lef`, `sg13g2_io_typ_1p2V_3p3V_25C.lib`, `sg13g2_io_fast_1p32V_3p6V_m40C.lib` and `sg13g2_io.v` byte-for-byte from IHP-Open-PDK `e73adb40` into `target/ihp13/pdk/sg13g2_io/{lef,lib,verilog}/`. Write a `README.md` there with the commit, the upstream paths, the SHA-256 of each file and the Apache-2.0 notice (design D3). Verify: `sha256sum` of each file matches the blob fetched with `gh api … ?ref=e73adb40`.
- [x] 1.2 **[edit]** Copy `bondpad_70x70.lef` and `bondpad_70x70.gds` from `pulp-platform/croc@c92505a9` (`ihp13/pdk/{lef,gds}/`) into `target/ihp13/pdk/bondpad/{lef,gds}/`, with a `README.md` giving the source commit, the SHA-256 and the SHL-0.51 licence (design D4). Verify: digests match croc's blobs at that commit.
- [x] 1.3 **[edit]** In `target/ihp13/klayout/scripts/fetch_klayout_tech.sh`, add `/ihp-sg13g2/libs.ref/sg13g2_io/` to the sparse set, keeping the stamp and pin unchanged. After checkout, add a `cmp` of every committed view from 1.1 against the fetched file, failing with the file name (spec `pad-ring` "Views and GDS from the same commit"). Verify with `make drc-tech` in the image:
  - a fresh fetch brings `sg13g2_io/gds/sg13g2_io.gds`;
  - a second run makes no network access;
  - flipping one byte in a committed view fails and names the file (scenario "A committed view drifts"; revert afterwards).
- [x] 1.4 **[eda]** Tech-LEF compatibility (design risk 1): in OpenROAD, `read_lef` the PDK submodule's `sg13g2_tech.lef`, then the new IO and bondpad LEFs, then `read_liberty` both IO corners. Verify: no errors, and `sg13g2_ioSite`/`sg13g2_cornerSite` exist. If a definition is missing, add only that definition as a supplementary LEF from `e73adb40`, recorded in the README.

## 2. RTL, simulation and the board pull list

- [x] 2.1 **[edit]** Rewrite the inner cells of `target/ihp13/src/mc_pad.sv` per design D1:
  - `mc_pad_in`: `sg13g2_IOPadIn` (`pad`/`p2c`)
  - `mc_pad_io`: `sg13g2_IOPadInOut16mA`, with `c2p_en(oe_i)` and no inverter
  - core supply: `sg13g2_IOPadVdd`/`IOPadVss`
  - IO supply: `sg13g2_IOPadIOVdd`/`IOPadIOVss`

  Delete `mc_pad_io_pu`/`mc_pad_io_pd`, and keep the `keep`/`dont_touch` attributes. Verify: `verilator --lint-only` on the file with `sg13g2_io.v` is clean.
- [x] 2.2 **[edit]** In `hw/iguana_chip.sv`, change the 15 `_pu`/`_pd` instances to `mc_pad_io`, each with a comment naming the board pull it needs. Instance names do not change. Verify: `grep -c "mc_pad_io_p[ud]"` finds 0, and the instance-name list is identical before and after (diff of `grep -o "pad_[a-z0-9_]*"`).
- [x] 2.3 **[edit]** In `Bender.yml`'s `ihp13` target and in `target/verilator/verilator.mk`, replace the behavioural file with `target/ihp13/pdk/sg13g2_io/verilog/sg13g2_io.v`. Add a file-scoped `lint_off SPECIFYIGNORE` only if Verilator warns. Verify: `bender script flist -t ihp13 …` lists the new file and not the old one, and the fast-lane lint passes locally.
- [x] 2.4 **[edit]** In `target/sim/src/fixture_iguana.sv`, add a board `pullup`/`pulldown` for each of the 15 pins in spec `pad-ring` "Pull list complete" (design D7). Verify: a Questa or Verilator SoC run of `helloworld.spm` prints `Hello World!` and exits 0 (spec scenario "SoC test still passes"). With the VIP's reset/boot-mode drive temporarily removed, those pins read their pull level, not X/Z (scenario "Undriven input in simulation"; revert afterwards).
  **Done, with local Verilator instead of Questa** (neither Questa nor an Xcelium chip-level lane is available).
  - **Harness:** a chip-level harness, `target/verilator/src/newt_verilator_chip_top.sv` (`make ig-sim-verilator-chip`), wraps `iguana_chip` with the `sg13g2_io` models and the board pulls. It leaves the boot-mode pins to their pull-downs.
  - **Result:** on 2026-12-01 it ran `helloworld.spm` to `Hello World!` and `[TB] Test PASSED (exit code 0, 216760 sys-clock cycles)`, in 38 min under emulation. That is scenario "SoC test still passes".
  - **Pulls:** boot mode 0 came only from the pull-downs, since the log shows the boot ROM setting up the LLC as SPM. That is scenario "Undriven input in simulation".
  - **Not run:** the Questa fixture's pulls in `target/sim/src/fixture_iguana.sv` are written but unrun.
  - **Waiver:** `verilator.vlt` waives `ASSIGNIN` for `hw/iguana_chip.sv` only. The default SoC-level lane is unchanged; the fast lane will confirm that.
- [x] 2.5 **[eda]** Run `make ig-xrun-bundle`. Verify: the bundle's file list includes `sg13g2_io.v` and not the old behavioural file. If the Xcelium VM is reachable, `helloworld.spm` passes there too; otherwise note that it was not run.
  **Done:** `make ig-xrun-bundle` passes (`check-bundle: OK`, 574 files), and `xrun.f` lists `target/ihp13/pdk/sg13g2_io/verilog/sg13g2_io.v` and no `sg13g2_iocell` file. Not run on the Xcelium VM. The bundle starts at `iguana_soc` and excludes `fixture_iguana.sv`/`tb_iguana.sv`, so it does not elaborate the pads.
- [x] 2.6 **[edit]** Add a "Pad ring and board pulls" section to `docs/pnr-pipeline.md`: the cell map (design D1), the 15 pins needing an external pull with their direction, and why the chip has none (spec `pad-ring` "Pins that need a board pull are documented"). Verify: the pin list matches 2.2's comments one to one.

## 3. Synthesis

- [x] 3.1 **[edit]** Point `target/ihp13/yosys/technology.mk` at `pdk/sg13g2_io/lib/sg13g2_io_typ_1p2V_3p3V_25C.lib`. Delete `target/ihp13/pdk/future/sg13g2_iocell/` and `target/ihp13/openroad/src/basilisk.strategy` (design D8). Verify: `grep -rnE "sg13g2_iocell|ixc013|vddcore|gndcore|vddpad|gndpad"` outside `openspec/` and `docs/infra-plan.md` finds nothing, or only history notes.
- [x] 3.2 **[lane]** Run the synth lane on the branch. Verify:
  - Yosys `CHECK` reports 0 problems.
  - The netlist has 68 signal and 80 supply `sg13g2_io` instances, and no pre-release cell (spec scenario "No pre-release cell left", netlist half).
  - The metrics summary's cell, area and DFF deltas against `synth-baseline.json` are recorded for the PPA table. `synth-baseline.json` is not reseeded (design D10).

  **Partly done (run 46724299360, 2026-12-01).** Synthesis passed. `pnr.yml` does not upload the Yosys reports, so `CHECK` and the metrics summary still need the synth lane, or the reports from the VM cache. Cell types in the floorplan checkpoints against `45365266924`'s:
  - 68 signal pads (7 `sg13g2_IOPadIn`, 61 `sg13g2_IOPadInOut16mA`) and 80 supply pads (16 `IOPadIOVdd`, 16 `IOPadIOVss`, 24 `IOPadVdd`, 24 `IOPadVss`), with no `ixc013*` cell left;
  - flip-flops unchanged (94,128 `sg13g2_dfrbp_1`);
  - other standard cells +1,965 (+0.22%), from ABC remapping.

  **Done (synth lane run 47789120395, 2026-12-07, 2 h 45 m).**
  - Yosys `CHECK` (`basilisk_synth.rpt`) reports 0 problems. The 671 "used but has no driver" warnings from the early pre-synthesis `CHECK` (step 18) are not new: run 37218328058 had the same 671.
  - The netlist has 7 `sg13g2_IOPadIn`, 61 `sg13g2_IOPadInOut16mA`, 16 `IOPadIOVdd`, 16 `IOPadIOVss`, 24 `IOPadVdd` and 24 `IOPadVss` (68 signal and 80 supply pads), and no `ixc013*`, `vddcore`, `gndcore`, `vddpad` or `gndpad` cell.
  - The metrics summary against `synth-baseline.json` (not reseeded): cells 735,953 → 875,404 (+18.95%), area 17,774,827 → 19,020,791 µm² (+7.01%), DFFs 89,499 → 94,128 (+5.17%). The baseline predates the Keccak coprocessor and the MMIO accelerator, so the coprocessor-era reference is run 37218328058 (both arms; `docs/results/sha3-ppa.md`). Against it:

    | | 37218328058 | 47789120395 | delta |
    |---|---:|---:|---:|
    | cells | 873,391 | 875,404 | +2,013 |
    | area (µm²) | 19,630,376 | 19,020,791 | −609,585 (−3.11%) |
    | DFFs | 94,128 | 94,128 | 0 |

    Every module's area is identical except `iguana_chip`'s own cells. The old ring (68 `ixc013` signal pads at 1,264,800 µm² plus 80 supply pads at 1,488,000 µm²) gives way to the `sg13g2_io` ring at 2,131,200 µm² (−621,600 µm²). The remaining top-level logic gains 2,013 cells (+12,015 µm²): `nor2_1` and `a21oi_1` up, `o21ai_1` and `mux2_1` down, from ABC remapping of the flattened logic around the pads.

## 4. Floorplan, pad ring and supply connections

- [x] 4.1 **[edit]** In `target/ihp13/openroad/scripts/init_tech.tcl`:
  - read the new IO Liberty (tt `typ_1p2V_3p3V_25C`, ff `fast_1p32V_3p6V_m40C`) and the IO and bondpad LEFs;
  - set `iocorner sg13g2_Corner`, `iofill` to the six `sg13g2_Filler*` cells (widest first), `iosite`/`iocornersite`, `bondPadCell bondpad_70x70`;
  - set `dont_use_cells` to `sg13g2_IOPad*`.

  Verify: 1.4's load script, now sourcing `init_tech.tcl`, runs clean.
- [x] 4.2 **[edit]** In `floorplan_ring_2way.tcl` and `floorplan_ring_4way.tcl` (design D2):
  - make the core the invariant, `(tapeout − 2·legacyCoreMargin 380)·scale`;
  - set `padD 180`, `padBond 70`, `floorMargin 70`, with the die equal to core + 2·320;
  - log the die and core.

  Verify: a floorplan-only local OpenROAD dry computation (or `utl::report` with the netlist absent, if possible) prints core 6,838 × 5,898 µm and die 7,478 × 6,538 µm at scale 1.25.
- [x] 4.3 **[edit]** Rewrite `target/ihp13/openroad/src/basilisk_io.tcl` (design D2, D4):
  - `make_io_sites` on the `sg13g2` sites with offset 70;
  - every `place_pad` location becomes core-relative (`old − 380` from the core edge), with the same order and names;
  - `place_corners`, then `place_io_fill`, `connect_by_abutment`, `place_bondpad -bond bondpad_70x70 -offset {5.0 -70.0} pad_*` and `remove_io_rows`;
  - drop `place_io_terminals`;
  - update the header's geometry table.

  Verify: a script check that every `pad_*.i_pad` from `iguana_chip.sv` is placed exactly once.
- [x] 4.4 **[edit]** In `power_grid_stripes.tcl` and `power_grid.tcl`:
  - global connections become `vdd`/`vss`→`VDD`/`VSS` and `iovdd`/`iovss`→`VDDIO`/`VSSIO`, plus the `*_RING` patterns;
  - remove the `VDDCORE`/`VSSCORE`/`VDDPAD`/`VSSPAD` lines;
  - after the grid, check the pad ring's supply connections (design D5, revised): all 48 core supply pads on `VDD`/`VSS`, every IO supply pin on `VDDIO`/`VSSIO`, and core-ring straps into the pad ring on each net, logged per edge; and put the pads' supply pins on the chip nets before `connect_by_abutment` in `basilisk_io.tcl`.

  In `chip.tcl`, the `*/PAD` don't-touch nets become `*/pad`. Verify: `grep -n "VDDPAD\|VDDCORE\|/PAD\]"` in `openroad/` finds nothing.
  **Done:** both greps are clean (the only hits left are earlier runs' DEFs under `out/`), and `scripts/pnr/common.tcl`'s `pnr_set_pad_dont_touch` is renamed too. A stub `iguana_chip` with only the 148 pad cells (no synthesis) ran the real 4-way floorplan up to macro placement, `basilisk_io.tcl` and `power_grid_stripes.tcl` in OpenROAD:
  - 148 bondpads inside the die, and all 72 IO terminals placed on bondpads;
  - core supply pads 48 with 0 pins off `VDD`/`VSS`, and 1,324 IO supply pins with 0 off `VDDIO`/`VSSIO`;
  - straps VDD 210 / VSS 221, north and south only;
  - `Power grid check VDD/VSS: clean`.
  - West/east straps (added after the 2026-12-01 decision, design D5): VDD 12 TopMetal2 straps and VSS 120 TopMetal1 strips, all strips connected. Straps per edge: VDD west 6, east 6, south 105, north 105; VSS west 60, east 60, south 110, north 111. Stub stream, seal and minimal DRC give `non-waived: 0`, with `run_drc.py` finding no items.
- [x] 4.5 **[lane]** Run `pnr.yml` on the branch with `stop_after=floorplan`, using the netlist from 3.2. Verify from the floorplan log and DEF:
  - die and core as in 4.2 (spec scenario "Die from the core");
  - every macro's offset and orientation from the core origin equal to `45365266924`'s floorplan DEF (scenario "Macros unchanged relative to the core"; a small script diffs the two DEFs);
  - 148 bondpads, each outside its IO cell and inside the die, with the IO terminals on them (scenario "Bondpads at the die edge");
  - `pdn_check_core_pads` passes (48 core supply pads on `VDD`/`VSS`, IO supply pins on `VDDIO`/`VSSIO`, straps per edge logged), and the `VDD`/`VSS` grid checks are clean (scenario "Every supply pad on its net");
  - the same pad order per edge as `45365266924` (scenario "Same pads, new cells").

  **First attempt, run 46724299360 (2026-12-01):**
  - Synthesis passed.
  - The floorplan stage failed after `pdngen`. With `-connect_to_pads`, `pdngen` trimmed 45 of 46 VDD core stripes short of the ring. The channel-repair removal then took them, and the 431 north/south pad straps, for repairs: 524 straps instead of 10. VDD lost 782 shapes (design D5, revised 2026-12-02).
  - Fix: drop `-connect_to_pads`, add `pdn_strap_ns_pads`, and limit the repair rule to straps inside the core.
  - Stub rerun with the removal on:
    - 74 north/south pads with one VDD and one VSS strip each;
    - straps per edge VDD 6/6/37/37 and VSS 60/60/37/37 (west/east/south/north);
    - 0 repair straps removed, grid checks clean;
    - all 49 + 49 core stripes reach the ring.
    - Stub stream, seal and minimal DRC: `non-waived: 0`, with no items.

  **Done, run 46838158408 (2026-12-02, commit `9c8afb0`, synthesis from the VM cache):**
  - Log: `Die: 7478.0 x 6538.0 um`, `Core: 320.16 321.3 7157.76 6214.32 um (14245 sites x 1559 rows …)`.
  - `North/south pad straps: 74 pads, VDD 74 strips, VSS 74 strips`. West/east as on the stub.
  - Core supply pads 48 with 0 off `VDD`/`VSS`, and 1,324 IO supply pins with 0 off `VDDIO`/`VSSIO`.
  - Straps VDD 6/6/37/37 and VSS 60/60/37/37 (west/east/south/north).
  - `PDN channel-repair straps removed: 10 (1404 shapes under them)`, the same as before the change. Both checks `ok (0 pre-existing)`, final checks `clean`.
  - Diff of the `power_grid` checkpoint DEF against `45365266924`'s `floorplan` DEF:
    - all 34 macros (SRAMs and delay lines) at the same offset and orientation from the core origin;
    - 148 `bondpad_70x70`;
    - 37 pads per edge, in the same order on every edge.
  - The run shows red only because `run_pnr.sh` exits 1 whenever the gate stage (`grt`) is never reached, which includes every `stop_after` before it. The status log has `floorplan ok`, `floorplan stop-after`.
  - `Same-net TopMetal1 gaps filled: 35706` (12 before): the gaps between neighbouring `TopVia2EWNS` TopMetal1 enclosures in the new north/south via arrays. They are same-net and harmless.
    Since fixed (2026-12-02): `pdn_via_array` adds one TopMetal1 box over each new array's cut enclosures. Stub rerun: fills 35,694 → 0, straps and grid checks unchanged; the real floorplan should be back to 12.
    Run 46930588593 (2026-12-02, `stop_after=floorplan`, green under `pass-deliberate-early-stops`): `Same-net TopMetal1 gaps filled: 12`; straps, repair removal (10 straps, 1,404 shapes) and grid checks as in 46838158408. Its `Core ring straps into the pad ring` line read VDD 6/6/68/68 and VSS 60/60/74/74 because the count took each rail-end TopMetal1 box for a strap. `pdn_pad_ring_straps` now counts only wires crossing the pad band's inner edge; stub rerun back to 6/6/37/37 and 60/60/37/37.
- [x] 4.6 **[edit]** Update `docs/pnr-pipeline.md`'s floorplan section: the core-invariant die, the margins, the pad pitch and bondpad placement, and the new pin names. Verify: the numbers match 4.5's log.

## 5. Timing constraints

- [x] 5.1 **[edit]** Before renaming anything, list every pad-pin selection in `basilisk.sdc`, `basilisk_postcts.sdc` and `chip.tcl`, with its expected match count derived from `iguana_chip.sv`. Examples: `pad_hyper_dq*`+`rwds` gives 9 `c2p` and 9 `c2p_en`; `pad_hyper_ck` gives 1; the RWDS clock pin gives 1; `pad_i2c*` gives 2; the USB GPIO pads count as many as the loop names. Verify: the table is in the PR description.
  **Table** (expected count per selection, from `iguana_chip.sv` and the constraints; there is no PR yet, so it is recorded here):

  | File | Selection | Pins/cells |
  | --- | --- | ---: |
  | `basilisk.sdc` | RWDS input clock `pad_hyper_rwds.i_pad/pad` | 1 |
  | `basilisk.sdc` | RWDS false path through `pad_hyper_rwds.i_pad/pad` | 1 |
  | `basilisk.sdc` | I2C pads `pad_i2c*.i_pad`; per pad `c2p_en`, `c2p` | 2; 1, 1 |
  | `basilisk.sdc` | USB false paths `*pad_gpio_<n>.i_pad/pad`, n = 0..7 | 1 each |
  | `basilisk.sdc` | USB D-/D+ `c2p` on the pad behind each `usb_d[mp]_o_<port>` | 1 each |
  | `basilisk.sdc` | Hyperbus `pad_hyper_dq*`+`rwds` `c2p` / `c2p_en` | 9 / 9 |
  | `basilisk.sdc` | Hyperbus clock `pad_hyper_ck.i_pad/c2p` | 1 |
  | `basilisk.sdc`, `basilisk_postcts.sdc` | Hyperbus DDR mux pads `$pad/c2p` (data muxes, RWDS mux) | 1 each |
  | `common.tcl`, `chip.tcl` | don't-touch nets on `*/pad` | all signal pads (not counted) |

- [x] 5.2 **[edit]** Add `expect_objs <n> <collection> <label>` (it errors with the label on a count mismatch) to the SDC, and route every selection from 5.1 through it. Rename the pins `PAD`→`pad`, `DIN`→`c2p`, `DOUT`→`p2c`, `OEN`→`c2p_en`. Set the driving cell to `sg13g2_IOPadInOut16mA -pin pad`, and the output load to 12 × the `sg13g2_IOPadIn` `pad` capacitance + 7 pF, with the Liberty value cited (design D6). Verify: `grep -nE "/(PAD|DIN|DOUT|OEN)\b|ixc013"` in `openroad/src` finds nothing.
- [x] 5.3 **[eda]** Load the constraints in OpenSTA on the 3.2 netlist with the new Liberty, as `make -C target/ihp13/yosys run-sta` does. Verify: no `expect_objs` error, the log shows the 5.1 counts (spec scenario "Hyperbus constraints still bind"), and temporarily reintroducing one `DIN` fails naming that constraint (scenario "A stale pin name"; revert afterwards).
  **Done on the floorplan checkpoint instead of the bare netlist** (run 46838158408's `basilisk.power_grid`, loaded as `pre_place` does: `pnr_init_tech`, `load_checkpoint`, `read_sdc`). That is the stricter case, because the floorplan has added the bondpads. The first full run (46935464762) failed at `pre_place` with `'GPIO 0 pad pin' matched 2 pad pins/cells, expected 1`: the USB loop's `*pad_gpio_$pad.i_pad/pad` also matched the bondpad `IO_BOND_pad_gpio_0.i_pad`, whose pin is also `pad`. It is now anchored like every other pad selection (`pad_gpio_$pad.i_pad/pad`). The `*/pad` in `pnr_set_pad_dont_touch` matches the bondpads too, but they sit on the same port nets, so that is harmless.
  - Fixed SDC: loads with 8 clocks and no `expect_objs` error. The log shows the 5.1 counts (Hyperbus DQ/RWDS `c2p` 9 and `c2p_en` 9, CK 1, I2C 1 each, USB D-/D+ 1 each).
  - Old pattern: fails with the run's error.
  - `pad_hyper_ck.i_pad/DIN` in place of `c2p`: fails with `'Hyperbus CK c2p' matched 0 pad pins/cells, expected 1`.

## 6. Chip finishing on the new ring

- [x] 6.1 **[edit]** In `target/ihp13/klayout/klayout.mk`:
  - the LEF list takes `pdk/sg13g2_io/lef/sg13g2_io.lef` and `pdk/bondpad/lef/bondpad_70x70.lef` in place of the old IO LEF;
  - the GDS list adds the fetched `sg13g2_io.gds` and `pdk/bondpad/gds/bondpad_70x70.gds`;
  - `GDS_IO_ALLOW` becomes empty;
  - `gds` gets the KLayout-tech fetch as a prerequisite.

  In `target/ihp13/artistic/newt.toml`, set the render `resolution` to the new die aspect (design D9). Verify: `make -n gds` lists the new inputs, and every path exists after `make drc-tech`.
- [x] 6.2 **[eda]** Stream the floorplan DEF from 4.5, which has the pads, bondpads and supply grid placed, with `make gds GDS_DEF=…`. Verify:
  - exit 0, and the log reports 0 empty allowed instances;
  - every `sg13g2_*` and bondpad instance has geometry (spec scenarios "Pad ring has geometry" and "Pad ring is filled").

  Then rerun with the fetched IO GDS moved away. Verify: it exits non-zero naming the IO cells (scenario "IO pads without GDS"; restore afterwards).
- [x] 6.3 **[long]** Run `make seal` and `make drc` on the 6.2 GDS (about 75 min on the VM, longer under emulation; or as a scratch lane run). Verify: the result is `non-waived: 0`. Otherwise:
  - add a waiver per shipped `sg13g2_io` or bondpad cell for each item inside one, with rule, count and evidence, in `drc-waivers.yaml`;
  - fix, rather than waive, any item at a pad abutment or between the ring and top-level geometry.

  This covers spec scenario "Pad ring items are waived per shipped cell", and catches pad-ring DRC before the full P&R run.
  **Early evidence, before any lane run** (stub DEF from 4.4: the 148 pads, bondpads, corners, IO fillers and the full core ring and stripes, with no core cells). In `newt-eda` under emulation:
  - `make gds` exits 0 with `empty allowed cells: 0`, and all 22 `sg13g2_io` cells and the bondpad are merged.
  - With `IO_GDS` pointed at a file without the IO cells, the stream exits non-zero and names `sg13g2_Corner`, `sg13g2_IOPad*` and `sg13g2_Filler*` with instance counts.
  - `make seal` gives a 7,562 × 6,622 µm ring.
  - `make drc` gives `non-waived: 0`, with no items at all: the pad ring, the abutments, the bondpads, the core-ring straps and the seal ring are clean under the minimal deck, so no pad-ring waivers are needed.

  `run_drc.py` needs the `klayout` Python module, which the `:dev` image of 2026-11-27 lacks; `newt-eda-art-test:local` has it. 6.2 and 6.3 still need the real floorplan DEF from 4.5.
  **Real floorplan DEF** (run 46838158408's `basilisk.power_grid.def`, streamed locally in `newt-eda-art-test:local`; KLayout leaves the ~875k unplaced standard cells out, so this checks the pad ring, bondpads, macros and supply grid):
  - `make gds` exits 0, `empty allowed cells: 0, instances: 0`; all 22 `sg13g2_io` cells and the bondpad are merged, and no instance is left without geometry.
  - `make seal` gives the 7,562 × 6,622 µm ring.
  - `make drc` (85 min under emulation) gives `non-waived: 0`. The only items are the existing `delay_line_D4_O1_6P000` waivers (Pas.b 2429, Pas.a 611, forbidden.pemwind 62, M2.a 2); none in a pad, a bondpad, an abutment or the core-ring straps, so no new waivers.
- [x] 6.4 **[edit]** Update `docs/pnr-pipeline.md`'s GDS, seal and DRC sections: no IO allow-list, the IO GDS fetch, the new waivers if any. Verify: the documented commands are the ones run in 6.2 and 6.3.

## 7. Reference run and PPA comparison

- [x] 7.1 **[lane]** Run a full `pnr.yml` on the branch, with P&R plus stream, seal, logo, minimal DRC and render. Verify:
  - the grt success gate passes;
  - the stream reports 0 empty allowed instances;
  - minimal DRC on the logo GDS gives `non-waived: 0` (spec scenarios "Only shipped IP items" and "Logo GDS passes like the sealed GDS");
  - the DEF contains no pre-release cell (scenario "No pre-release cell left", DEF half).
  **Attempts** (2026-12-02):
  - 46935464762: `pre_place` failed on the SDC's GPIO pad selection, which also matched a bondpad (fixed in 5.3).
  - 46948950059 (resumed from the floorplan): `pre_place` failed in `repair_tie` with `ODB-0372 … dont_touch net VSS`. `pnr_set_pad_dont_touch` took the nets of every `*/pad` pin, and the bondpads on the 64 supply pads put VDD/VSS/VDDIO/VSSIO in that set. It now takes only the `sg13g2_IOPad*` cells' `pad` pins: the 68 signal-pad nets, as with the old library; same in `chip.tcl`. Local `pre_place` on run 46838158408's floorplan checkpoint: `pre_place ok` (6,638 tielo + 19,153 tiehi inserted, 69,503 buffers removed).
  - 46972497796 (resumed from the floorplan): `pre_place`, `gpl` and `dpl` ok; `cts` failed in clk_sys latency balancing with `ODB-0372 … IO_BOND_pad_clk.i_pad/pad of dont_touch net clk_i`. `place_bondpad` connects each bondpad's `pad` pin to its IO cell's pad net, so every signal port net has a second load, and the balancer tried to put delay buffers in front of it. `cts.tcl` now detaches the 68 signal bondpads for `clock_tree_synthesis` only (`pnr_detach_bondpads`/`pnr_attach_bondpads` in `common.tcl`), so the trees are built as in `45365266924`. Round trip on the local `pre_place` checkpoint: 68 detached, supply bondpads untouched, all 148 connections and dont-touch flags identical afterwards.
  - 47000968607 (resumed from `dpl`): the same `cts` error. Only 52 bondpads were detached: the filter took `SIGNAL` nets, and by `dpl` the 16 clock port nets, `clk_i` among them, are typed `CLOCK` (the `pre_place` test did not see that). It now skips only `POWER`/`GROUND` and fails unless it detaches one bondpad per signal pad. On 46972497796's `dpl` checkpoint: net types SIGNAL 52, CLOCK 16, POWER 40, GROUND 40; 68 detached, including `clk_i`'s; round trip identical.
  - 47004891027 (resumed from 46972497796's `dpl`): every stage `ok`, `cts` detached and re-attached 68 bondpads, the stream has 0 empty allowed instances, and the DEF has no pre-release cell. But minimal DRC gives `non-waived: 30` (M3.b 17, V3.a 4, M2.b 3, V2.a/V3.b/V4.b 2 each), and `drt` ended with 3,345 markers (3,304 shorts), against 0 on `45365266924`. 3,344 of them are at y < 500 µm, mostly inside the south pad row and the bondpad strip, on core nets shorting VDDIO/VSSIO/VDD/VSS or the pad, corner and bondpad OBS. The global router put them there: 2,433 guides lie wholly inside the south ring, and all 6,353 congested ring gcells report capacity 0. So `-allow_congestion` overflow spilled through blocked gcells; the OBS is honoured. `grt` overflow is 16,707 against 6,795; outside the ring the core's south band (y 250–750 µm) carries about 7,600 against 3,900, while the rest of the die improved (997 against 1,870). Cause: the bondpad strip. Between the bondpads, the 70 µm band from the die edge to the IO cells held no cells, so it was free routing space next to a zero-capacity pad row. All 1,624 guides in the south strip run in those gaps (about 157 mm of Metal2/Metal4), and 632 more cross the pad row to reach them. `45365266924`'s pads reached the die edge, and it had no guide in its ring despite 4,560 overflow in the core's southern 500 µm (7,256 here). Core-relative cell density and Metal2–Metal5 power metal along the south edge match the baseline within a few percent. Fix: `pnr_block_bondpad_strip` (`common.tcl`, called from `pnr_apply_routing_layers`) puts routing obstructions on Metal1–TopMetal1 over the strip's gaps, leaving the bondpads alone. On 46972497796's `dpl` checkpoint: 152 gaps × 6 layers = 912 obstructions, 1.24 mm² per layer, no overlap with any IO cell, filler, corner or bondpad, nothing added on a second call. The KLayout stream does not output DEF blockages.
  - 47233625343 (from 47004891027's `cts`, `stop_after=grt`, commit `caea04c`): 912 obstructions added. Guides wholly inside the south ring: 4, against 2,433. Ring overflow: 51, against 7,952. Total `grt` overflow: 10,308, against 16,707 (`45365266924`: 6,795). The core's south 500 µm still carries 8,229 overflow, against 4,560 on the baseline.
  - 47296312662 (from 47233625343's `grt`): every stage `ok`. Stream: 0 empty allowed instances. Minimal DRC: `non-waived: 0`, with only the four delay-line waivers at the baseline's counts. But `drt` ends with 23 markers, against 0 on the baseline, still falling at the last iteration (47 → 23). They are all shorts, which the minimal deck does not check:
    - 10 on Metal2 at x 2,027–2,090, y 475–499: CVA6 nets at the core's south edge.
    - 9 on Metal3 at x 6,168–6,172, y 1,375–1,716: `slink_rcv_clk_i_0_` and one other net against VDD. This is the serial-link cluster in `docs/infra-plan.md` ("If it returns in a later run, that is where to look"), 60 µm closer to the origin with the smaller die.
    - 2 singles on Metal5.
  - 47545270546 (from 47296312662's `ant`, `resume_exclude=drt final`, `drt_end_iter=64`): cancelled from outside the job after 7 h 10 m of `drt`. No step timeout, concurrency cancel, watchdog or runner loss explains it. No routed design or router figures came out of it.
  - 47613033950 (the same inputs again, 2026-12-06): `drt` ends with 0 markers after 54 iterations (the router's count), the trajectory after iteration 28 running `23,23,23,22,22,26,26,8,8,8,8,5,5,5,5,3,3,3,2,2,1,1,1,1,…`. `drt` plus `final` took 8 h 09 m, against 5 h 47 m for `45365266924`'s 28-iteration `drt`. Stream: 0 empty allowed instances. Minimal DRC on the logo GDS: `non-waived: 0`, with only the delay-line waivers (Pas.b 2,429, Pas.a 611, forbidden.pemwind 62, M2.a 2). Routed DEF: no `ixc013_*`, `vddpad`, `gndpad`, `vddcore`, `gndcore`, `corner`, `filler*u` or `power_cut*` instance. The pad ring is 148 `sg13g2_io` pads (IOPadInOut16mA 61, IOPadIn 7, IOPadVdd/Vss 24 each, IOPadIOVdd/IOVss 16 each), 4 `sg13g2_Corner`, 510 `sg13g2_Filler*` and 148 `bondpad_70x70`. `drt-antenna`: 8,502 nets / 11,148 pins (`45365266924`: 8,317 / 10,848). It was the 7.1 run until the timing comparison against `45365266924` (next bullet) exposed a constraint gap.
  - Timing gap in that chain (2026-12-07). At `grt` it gives WNS −15.42 ns / TNS −128,470 ns, against −7.63 / −70,144 on `45365266924`. The gap starts in `gpl`'s `repair_timing`, which ran from WNS −212.5 ns and ended at −212.4 ns, inserting 325 buffers and upsizing 852 cells. The baseline ran from −16.1 to −3.9 ns with 3,951 buffers and 2,269 upsizes. `cts` then ended at −3.97 ns against −2.60. The −215 ns path in `basilisk.gpl2.rpt` (run 46972497796): `clk_i` → `pad_clk` p2c → the HyperBus DDR TX mux select → `pad_hyper_dq_1` c2p → pad → back in through the same pad's p2c → `rx_rwds_fifo_in_9__reg/D`. Pre-CTS the `sg13g2_IOPadIn` clock pad drives all 92,867 clk_sys sinks (269.8 pF, 183.5 ns). `basilisk.sdc` false-paths this pre-CTS clock-as-data path only `-to` the pad's `c2p`, and the loop back into the receive FIFO does not end there. With the old pads the clock pad's delay was small, so the loop stayed hidden. Whether OpenSTA times the loop depends on where it breaks the loop through the bidirectional pad. A fresh session on the repaired database does not time it (WNS −15.6 ns), but after `repair_design` in the same session it does. Fix: `basilisk.sdc` false-paths `-through <pad>/c2p -through <pad>/p2c` for the nine DQ/RWDS pads. The PHY never captures its own output, so the exception holds at every stage and `basilisk_postcts.sdc` leaves it in place. Local check on 46972497796's `gpl_fix` (`pnr_load`, then `repair_design`, as `gpl.tcl` does): WNS −212.5 → −15.65 ns, TNS −198,651 → −183.7 ns. No path remains through `pad_clk.i_pad/p2c` or through the pad loop. The worst path is clk_sys at −15.65 ns, the `clk_hyp_rwdsi` group is at −5.48 ns, and the other groups are unchanged. `set_ideal_network` on the clock pads' p2c pins moved only the clk_sys group, and `set_annotated_delay` is not in this OpenROAD build. The SDC is not part of the synth cache key, so the rerun resumes from 46972497796's `pre_place`.
  - 47901066235 (commit `de006ef`, resumed from 46972497796 with `resume_exclude=gpl gpl_fix gpl_repaired gpl2 dpl`, `drt_end_iter=64`, 2026-12-07): every stage through `ant` `ok` (16,971 jumpers). `gpl`'s `repair_timing` now runs −15.65 → −5.35 ns, with 2,681 buffers and 1,545 resizes. WNS/TNS per stage, against the old-pad chain 45262070315: `gpl2` −8.26 / −76,585 (−8.11 / −74,342); `dpl` −0.87 / −102 (−0.87 / −120); `cts_unrepaired` −8.52 / −67,803 (−7.47 / −66,432); `cts` −3.36 / −34,336 (−2.60 / −27,539); `grt` −14.51 / −111,493 (−8.75 / −73,790; 45365266924: −7.63 / −70,144). `drt` hit the 24 h step timeout (exit 124) at iteration 47 of 64 with 153 violations, so `final` was skipped and there is no routed DEF. The `grt` worst path is a Keccak CV-X-IF XOR chain with long wires.
  - Congestion behind that `grt` gap (2026-12-09). `grt` overflow is 11,327 against 45365266924's 6,795; wirelength 155.5 m against 149.7 m. Core size is identical, only shifted 60 µm. The extra overflow is all in the core's south 500 µm band (9,216 against 4,560; the rest of the core is ~1,890 against ~2,230), hottest at x 1,000–2,500 µm, near `pad_clk`. Vertical overflow there is 3,881 against 1,574 at similar capacity, so it is demand, not lost capacity. Cause: the clk_sys register tree. The baseline's CTS kept build 2 (exponent 3): 11 levels, 14,383 buffers. This chain kept build 1 (default exponent): 12 levels, 16,428 buffers, 4,096 last-level nets against 2,048, with 1,344 clock buffers in the south band against 975. A local sweep on 47901066235's `dpl` (the `cts.tcl` sequence up to `pnr_report_clock_trees`): default 12 levels / 16,428 buffers / 47 near-empty nets; exponent 2 11 / 14,380 / 47; 3 13 / 20,524 / 8,239; 5 14 / 31,533 / 19,242; 6 13 / 20,279 / 7,309. Exponent 2 reproduces the baseline's tree, so `pnr.yml` gains a `cts_clustering_exponent` input (`PNR_CTS_CLUSTERING_EXPONENT`), to rerun from 47901066235's `dpl` with exponent 2.
  - 48214832336 (commit `25dbe85`, resumed from 47901066235 with `resume_exclude=cts grt grt_repaired ant ant_jumper drt final`, `cts_clustering_exponent=2`, `drt_end_iter=64`, 2026-12-09): every stage `ok`. `cts` builds clk_sys at 11 levels / 14,380 buffers, as the sweep predicted. WNS/TNS: `cts_unrepaired` −8.67 / −68,513, `cts` −3.43 / −32,844, `grt` −11.67 / −101,447 (45365266924: −7.63 / −70,144). `grt` overflow 8,068 (was 11,327; baseline 6,795), wirelength 151.4 m. `drt` ends with 0 violations after 36 iterations in 7.6 h. Stream: 0 empty allowed instances. Antenna: 17,274 jumpers. Minimal DRC: `non-waived: 2`, the delay-line waivers at the baseline's counts:
    - M2.b at (3569.6, 2810.5): net `_079887_` (CVA6) jogs 5 nm (x 3569700 → 3569705) between its Via1 pin access and the wire above, a same-net Metal2 notch the router does not see.
    - TM1.b at (2171.1, 3915.1): net `net519552` (Keccak MMIO) has its TopVia1 at x 2173500, 60 nm off its Metal5 wire, so its TopMetal1 cover is 1.61 µm from a VDD TopVia2 cover (rule 1.64 µm; the parallel run is only 0.37 µm).
    Fix: `final.tcl` applies the checked-in edits in `src/basilisk_route_patches.tcl` through `scripts/pnr/route_patch.tcl` (straighten the jog at x 3569700; move the TopVia1 and the TopMetal1 start to x 2173560, 1.67 µm). Local checks: the same edits on the DEF, streamed with the lane's image and checked with `run_drc.py --minimum_drc` on 40 µm windows, clear M2.b and TM1.b and change no other count, against the lane's sealed GDS as the positive control. On 48214832336's `drt` checkpoint, the decoded wires of both nets equal the DEF's items before and after patching, and a second pass skips both with the stale-patch warning.
  - 48446420637 (commit `54a8dbe`, resumed from 48214832336 with `resume_exclude=final`, 2026-12-10): `final` `ok`, with `Route patch: … applied` for both nets (4 and 3 edits). Stream: 0 empty allowed instances. Minimal DRC: `non-waived: 0`, with only the four delay-line waivers at the baseline's counts (Pas.b 2,429, Pas.a 611, forbidden.pemwind 62, M2.a 2). This is the 7.1 reference run, with placement from 47901066235 and CTS through `drt` from 48214832336.
  - Timing gap after 48446420637 (2026-12-10). `grt` WNS −11.67 / TNS −101,447 ns against 45365266924's −7.63 / −70,144; at `cts` −3.43 against −2.60, so the gap opens in global routing. Only `clk_sys` is worse; the worst path is a Keccak CV-X-IF round XOR chain (baseline: CVA6 dcache write buffer). Wirelength is 151.4 m against 149.7 m, but Keccak CV-X-IF nets routed over 2× their HPWL rose from 313 to 893 (extra wire 0.52 → 1.69 m; e.g. `net68028` 8,592 µm routed on 2,089 µm HPWL), detouring north of the cluster on Metal4/Metal5. gpl placed that cluster ~435 µm further east and ~10% denser; CVA6 and Keccak MMIO detour less than in the baseline. Router-side knobs do not recover it, both resumed from 48214832336's `cts` with `stop_after=grt`: 48585354660 (commit `89dded6`, `grt_critical_nets=10`) is bit-identical, since 10 is OpenROAD's default; 48615210064 (commit `578e301`, `grt_resistance_aware=15`) gives −11.88 / −102,977, overflow 8,066, 151.8 m, the same worst path. The gap is placement-dependent wiring of Keccak CV-X-IF, not the pad ring itself.
- [x] 7.2 **[edit]** Build the PPA table in `docs/infra-plan.md` Phase 19 Stage C: die and core area, cell count and area, WNS/TNS per corner, power, and detailed-route and antenna counts, for 7.1 against `45365266924`. Give each difference a cause (pad Liberty, removed OEN inverters, the 9.8 pF output load against 20.3 pF, die area), or mark it unexplained (spec "Comparison on record"). Verify: every row has both values and a cause column.
- [x] 7.3 **[edit]** Replace `docs/figures/die/` with the plain and annotated renders from 7.1, and update `docs/figures/die/README.md` with the run and commit (spec scenario "Thesis figure"). Verify: the README names 7.1's run ID and the images show the pad ring.
- [x] 7.4 **[edit]** Update `AGENTS.md` only where a command or path changed: `make gds` now fetches the IHP checkout, and the old `future/sg13g2_iocell` path is gone. Tick Stage C in `docs/infra-plan.md` with the run IDs, and note that Stage D is unblocked. Verify: `grep -rn "sg13g2_iocell" AGENTS.md docs/` finds only history notes.

## 8. Integration

- [x] 8.1 **[edit]** `openspec validate public-io-ring --strict` passes, and the fast lane (lint, sw, unit and SoC sim, coprocessor synth) is green on the PR. Verify: command output and the PR checks.

  Done on `a2ead19` (2026-12-07): `Change 'public-io-ring' is valid`; PR #126's CI run 47785881774 passed lint, sw, sim-unit, sim-soc and synth-coproc. Rechecked on `aa3ec59` (2026-12-11, after 7.2–7.4): `Change 'public-io-ring' is valid`; CI run 48697021849 passed the same five jobs.

## Workflow follow-up

- After merge, rerun 7.1 on `main` as the recorded reference run, update the Stage C entry and the figure README to that run ID if they differ, then archive the change. Archiving syncs `pad-ring` (new) and `chip-finishing`. Done 2026-12-11: 48740858196 (`main` at `ee43c26`, resumed from 48446420637 with `resume_exclude=final`, `cts_clustering_exponent=2`, `drt_end_iter=64`) gives the same result as 48446420637: `final` `ok`, both route patches applied (4 and 3 edits), 0 empty allowed instances, minimal DRC `non-waived: 0` with the same four delay-line waivers. The Stage C entry, the figure README and the renders now use it.
- Stage D (fill, full DRC, antenna) starts from this change's GDS.
- Possible follow-up (design Open Questions): direction-specific cells (`IOPadIn`/`IOPadOut*`) and other drive strengths, measured against this reference.
