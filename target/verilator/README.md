# Verilator simulation lane

An open-source (Questa-free) simulation flow for the digital SoC, built from
scratch: a Verilator model of `iguana_soc` (compiled with `-D NO_HYPERBUS`)
driven by a C++ testbench that bit-bangs the real JTAG-DTM + RISC-V Debug
Module protocol to preload an ELF and run it, exactly the way a hardware
debugger would. See `openspec/changes/archive/2026-10-06-verilator-sim-flow/`
for the full design rationale and implementation record.

**Status: passing end-to-end (2026-10-06).** `make ig-sim-verilator` boots
`helloworld.spm.elf`, which prints `Hello World!` and exits 0, in about 2 min.
The project's own `sha3_smoke.spm.elf` (CV-X-IF Keccak coprocessor) passes
on the same model too. The long-standing "frozen `DMSTATUS`" blocker was the
C++ driver shifting JTAG data MSB-first; the DTM expects LSB-first. See
`openspec/changes/archive/2026-10-06-verilator-sim-flow/`
(tasks.md section 3, design.md addendum) for the investigation log.

## What is and isn't simulated

- **DUT:** `iguana_soc` — the digital SoC (`cheshire_soc` + this project's
  config), **not** the padded chip top (`iguana_chip`) and **not** with
  hyperbus attached. Built with `NO_HYPERBUS`, iguana_soc's own tie-off
  escape hatch.
- **No hyperbus/DRAM.** Anything that needs external memory (boot modes
  other than SPM, `PRELMODE=1`) is out of scope for this lane and rejected
  at startup with a clear error rather than hanging.
- **No pads** in the default build. JTAG/UART/etc. are driven as plain digital
  signals, not through `iguana_chip`'s I/O cells.
- **Chip-level variant:** `make ig-sim-verilator-chip [BINARY=...]` builds the
  same run on the padded `iguana_chip` instead (harness
  `src/newt_verilator_chip_top.sv`, change `public-io-ring`). It uses IHP's
  `sg13g2_io` pad models, with the board's pull-ups and pull-downs on the pins
  that need them, and boots from the pulled-down boot-mode pins. Still
  `NO_HYPERBUS`: the Hyperbus pads see `iguana_soc`'s tie-offs. It builds into
  `obj_dir_newt_verilator_chip_top/`, about 38 min under amd64 emulation on an
  M3 Max. `verilator.vlt` waives `ASSIGNIN` for `iguana_chip.sv` only (its pad
  pins are `input`, wired to the pads' `inout`).
- Questa (`make ig-sim-rtl` and friends) is untouched and remains the
  waveform-debug target, including the hyperram-backed full-chip fixture
  this lane doesn't cover.

## Building and running

Requires the `newt-eda` container (or an environment with the same tools:
Verilator ≥5, a native C++ compiler, `bender`, `riscv64-unknown-elf-gcc`).

```bash
# apply the SoC's CVA6 configuration to the CVA6 checkout (once per fresh
# dependency checkout; ig-hw-all also does it)
make ig-hw-cva6

# build the model (verilate + compile; the long step, several minutes)
make ig-verilator-model

# build a test binary, if you haven't already
make ig-sw-all

# run it (defaults to sw/tests/helloworld.spm.elf, BOOTMODE=0, PRELMODE=0)
make ig-sim-verilator

# override the binary/mode/timeout from the command line
make ig-sim-verilator BINARY=sw/tests/other.spm.elf TIMEOUT_CYCLES=5000000
```

`ig-sim-verilator` depends on `ig-verilator-model`, so a single invocation
builds the model (if needed) and runs it. Changing the test binary alone
does **not** trigger a rebuild of the model; re-running `ig-hw-cva6` does.

`ig-hw-cva6` rewrites CVA6's config package in the dependency checkout
(scoreboard depth, caches, …; the scoreboard depth also sets the CV-X-IF id
width). Without it the model would silently simulate stock CVA6 parameters,
so the model build refuses to start and fails with:

```text
error: CVA6 config not applied - run 'make ig-hw-cva6' (or ig-hw-all) first
```

### In CI

The fast lane's `sim-soc` job (`.github/workflows/ci.yml`) runs this flow on
every PR from a fresh checkout: `ig-hw-cva6`, the two ELFs, the model, then
`helloworld.spm.elf` and `sha3_smoke.spm.elf` as separate steps, each with
its own `TIMEOUT_CYCLES`. It is a required status check on `main`.

### Plusargs (for invoking the built binary directly)

| Plusarg | Default | Notes |
| --- | --- | --- |
| `+BINARY=<path>` | — (required) | ELF to preload and run |
| `+BOOTMODE=` | `0` | Only `0` (SPM boot) is supported; anything else is rejected |
| `+PRELMODE=` | `0` | Only `0` (JTAG/SBA preload) is supported; anything else is rejected |
| `+TIMEOUT_CYCLES=` | `20000000` | Sys-clock cycle budget before the run is declared timed out (non-zero exit) |
| `+UART_BAUD=` | `115200` | Must match what the test binary configures (matches `sw/tests/helloworld.c`'s `__BOOT_BAUDRATE`) |

### Exit codes

`0` on a passing run (the target program reached `_exit(0)`); the target's
own nonzero return code if it exited with one; `1` on a timeout or a
JTAG/DM protocol error (printed to stderr before exiting). Test programs
should fail with an **even** exit code. Odd codes are erased by Cheshire's
crt0/boot ROM handshake before the end-of-computation poll sees them, and the
run then times out instead of failing (`docs/infra-plan.md` Phase 16).

## SHA-3 cycle benchmarks and the cross-check against Xcelium

`make ig-sim-verilator-bench` runs the two cycle benchmarks on the model in
parallel. These are the programs behind every reported cycle figure
(`docs/results/sha3-ise.md`, `sha3-mmio-uncached.md`):

- `sha3_bench.spm`: warm caches;
- `sha3_bench_long.spm`: the message is evicted from the D-cache.

The target writes into `BENCH_OUT`, in the layout `scripts/sha3_eval.py`
reads:

```text
target/verilator/out/bench/        (BENCH_OUT; gitignored)
  MANIFEST                         commit, dirty flag, Bender.lock hash, Verilator
                                   version, per-test budget/wall time/exit code,
                                   sha256 of each ELF
  sha3_bench.spm/run.log           full simulator output (JTAG, UART, verdict)
  sha3_bench_long.spm/run.log
```

The target exits non-zero if either program fails, has a digest mismatch or
exceeds its cycle budget. Both logs and the MANIFEST are written either way.

| Variable | Default | Meaning |
| --- | --- | --- |
| `BENCH_ELF_DIR` | `sw/tests` | Directory holding the two ELFs. Set it to an extracted Xcelium bundle's `elf/` to run the very binaries behind the reported figures. Changing it never rebuilds the model |
| `BENCH_OUT` | `target/verilator/out/bench` | Output directory |
| `BENCH_TIMEOUT_sha3_bench` | `60000000` | Sys-clock cycle budget (the program takes 28.11M) |
| `BENCH_TIMEOUT_sha3_bench_long` | `40000000` | Sys-clock cycle budget (the program takes 18.35M) |

To compare with the Xcelium results of the same bundle:

```bash
tar -C /tmp -xzf newt-xrun-<sha>.tar.gz newt-xrun-<sha>/elf
make ig-sim-verilator-bench BENCH_ELF_DIR=/tmp/newt-xrun-<sha>/elf
scripts/sha3_crosscheck.py --ref target/xcelium/out/<results dir> \
    --test target/verilator/out/bench --out docs/results/sha3-verilator-crosscheck.md
```

`scripts/sha3_crosscheck.py` requires:

- identical retired-instruction counts;
- cycle counts within 5 % per point;
- mean Table I speedups within 2 %;
- identical crossover brackets.

The two simulators do not agree cycle for cycle where cache refills and
evictions decide the timing (mostly `sw-xkcp-opt64` and the uncached runs).
See `docs/results/sha3-evaluation.md`, "Simulator cross-check". Compare the
**same ELFs** on both sides: separately built ELFs move the `opt64` cycle
counts by code layout alone, and the report flags differing ELF hashes.

**Run time.** Native amd64 runs at about 31k cycles/s, so about 15 min for
`sha3_bench` and 10 min for `sha3_bench_long`, run in parallel. On Apple
silicon the `newt-eda` image runs under amd64 emulation at about 2.2k
cycles/s: 3 h 24 min and 2 h 22 min, plus about 23 min to build the model.
Prefer a Linux amd64 host for this target.

## Known environment gotcha (local Docker/virtiofs, not this flow's design)

On some local Docker Desktop / Rancher Desktop setups (macOS, bind-mounted
repo), any in-container `bender script`/`bender checkout` invocation can
corrupt `.bender/git/checkouts/` (a `hardlink different from source` /
`already exists and is not an empty directory` git error) due to how the
virtiofs bind mount handles git's local-clone hardlink optimization. This
is not specific to the Verilator lane — it affects any Make target that
triggers a fresh Bender checkout from inside the container on such a setup,
and is not expected on a native Linux CI runner. If you hit it, do the
following:

1. Run `bender checkout` **on the host** first. If you are building software,
   also run the `sw/deps/printf` submodule init there. Cheshire's recursive
   checkout pulls an unused `buildroot` submodule from
   `git://git.buildroot.net`, which often refuses the connection. Redirect it
   as [AGENTS.md](../../AGENTS.md) ("Buildroot clone") describes, either
   globally or for the one command:

   ```bash
   GIT_CONFIG_COUNT=1 \
   GIT_CONFIG_KEY_0=url.https://gitlab.com/buildroot.org/buildroot.git.insteadOf \
   GIT_CONFIG_VALUE_0=git://git.buildroot.net/buildroot \
   bender checkout
   ```

2. Run the container step through `./use-docker.sh`, with no other host- or
   container-side `bender` call running at the same time.

This works only because `use-docker.sh` mounts the repository at **its own
host path** (`docker-compose.yml`). Bender names checkout directories after
the absolute repository path. Under a different mount point, such as a
plain `docker run -v $PWD:/app`, the container treats the host's checkouts
as stale, removes them and re-clones, which brings back the error. If you
call `docker run` yourself, use `-v "$PWD:$PWD" -w "$PWD"`.
