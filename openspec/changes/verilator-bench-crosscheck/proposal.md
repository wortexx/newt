# Proposal

## Why

Every RQ1 cycle count in the thesis comes from the licensed Xcelium lane. A
thesis reviewer asked for the `kperm`/`opt64` benchmark to be run on
Verilator and for a Verilator path in the reproduction guide (Appendix F).

A manual spike (`docs/results/verilator-cycle-crosscheck.md`) ran the
`b1fa596` bundle's `sha3_bench` and `sha3_bench_long` ELFs on the existing
Verilator model:

- `minstret` matched on every line, and warm `kperm` cycles matched exactly.
- `mcycle` differed elsewhere by up to 3.0 %. Every crossover was
  unchanged, and the headline mean speedups were unchanged or moved by one
  unit.

The spike needed manual steps that a reader of the guide cannot reproduce:

- a timeout override;
- extracting UART lines from logs by hand;
- an ad-hoc comparison script;
- two container workarounds.

This change makes the cross-check a repository command with a stated,
justified pass criterion.

## What Changes

- **A benchmark target on the Verilator lane.** `make ig-sim-verilator-bench`
  runs `sha3_bench.spm` and `sha3_bench_long.spm` on the Verilator model.
  - Each program gets a cycle budget that fits it.
  - By default it runs the freshly built ELFs. `BENCH_ELF_DIR=` points it at
    another set, such as an Xcelium bundle's `elf/`.
  - It writes one `<test>/run.log` per program plus a `MANIFEST`, in the
    layout `scripts/sha3_eval.py` already reads. The manifest records the
    commit, the dirty flag, the `Bender.lock` hash, each ELF's sha256 and
    the Verilator version.
- **A cross-check script.** `scripts/sha3_crosscheck.py` compares two result
  sets, normally an Xcelium reference and a Verilator run. It fails unless:
  - the `minstret` values are identical;
  - each `mcycle` point is within a stated tolerance;
  - the derived Table I mean speedups and the ISE-versus-MMIO crossovers agree.

  It writes a Markdown report.
- **A container mount fix.** `use-docker.sh` and `docker-compose.yml` mount
  the repository at its host path instead of `/app`. Bender names its
  checkout directories after the absolute repository path, so under `/app`
  the container discards host checkouts and re-clones them. Those re-clones
  fail on macOS bind mounts with git's "hardlink different from source"
  error.
- **Documentation.**
  - `target/verilator/README.md` documents the benchmark target, its run time
    (native amd64 versus emulated on Apple silicon) and the checkout
    prerequisites, including the buildroot redirect.
  - The spike's hand-written `docs/results/verilator-cycle-crosscheck.md` is
    replaced by the script's generated report.

Flow stages touched: **sim** (Verilator lane), **sw** (evaluation scripts
only; no benchmark program changes), and local tooling (the container entry
point). No RTL, synth, backend or CI workflow changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `sha3-evaluation`: adds a requirement for an open-simulator cross-check
  of the cycle counts. It states what must match exactly (instruction
  counts), what may differ within a tolerance (cycle counts), and what
  derived figures must agree.
- `verilator-sim`: adds a requirement for a benchmark run target that
  produces results in the evaluation's input layout, with a manifest and
  per-program cycle budgets.
- `eda-tooling-image`: the "Local developer entry points use the new image"
  requirement changes the repository mount. The repository is mounted at
  its host path, not at a fixed `/app`, so dependency checkouts made on the
  host stay valid inside the container.

## Impact

- **New files**
  - `scripts/sha3_crosscheck.py`, which reuses `sha3_eval.py`'s parsing and
    fits
  - `docs/results/sha3-verilator-crosscheck.md` (generated), which replaces
    `docs/results/verilator-cycle-crosscheck.md`
- **Modified files**
  - `target/verilator/verilator.mk` (new target)
  - `target/verilator/README.md`
  - `use-docker.sh`, `docker-compose.yml`
  - `scripts/sha3_eval.py` is reused unchanged: its functions are already
    importable
- **Users of `use-docker.sh`:** the shell now opens in the repository's host
  path instead of `/app`. Nothing in the repository hardcodes `/app`.
- **Cost:** about 25 min on a native amd64 host, but about 6 h for the pair
  (23 min model build plus 3.4 h and 2.4 h, run in parallel) under amd64
  emulation on Apple silicon. Not a CI gate.
- **Outside this repository:** the thesis text (ch3 Evaluation Method, ch3
  "Using Xcelium…", Appendix F) is updated by hand from the generated report.
  That edit is not part of this change.
