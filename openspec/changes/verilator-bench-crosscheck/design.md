# Design

## Context

See proposal.md (Why) for the motivation. The spike behind this change is
recorded in `docs/results/verilator-cycle-crosscheck.md`. These facts from
it shape the design:

- **Nothing in the model, harness or programs needs to change.**
  - The existing Verilator model (`ig-verilator-model`) and harness
    (`newt_tb.cpp`) run both benchmark ELFs to completion.
  - The harness prints UART output to stdout without the `[UART]` prefix.
    `scripts/sha3_eval.py`'s regexes use `search`, so it parses those lines
    unchanged.
  - `sha3_eval.py` finds every `run.log` under a directory and reads a
    `MANIFEST` for provenance. It prints the manifest text up to the
    `tests:` line.
- **Program lengths.** `sha3_bench` runs for 28.11M system cycles and
  `sha3_bench_long` for 18.35M. `ig-sim-verilator`'s default
  `TIMEOUT_CYCLES` is 20M.
- **What differed between the simulators.** `minstret` matched on every
  line. `mcycle` differed by up to 3.01 % per point (warm `sw-xkcp-opt64`)
  and 1.59 % (uncached `ise-shatr`).
  - Averaged speedups differed by up to 1.39 %.
  - Every crossover fell in the same measured bracket.
  - Xcelium alone showed a spread of about 3 % in SHA3-256 `opt64` between
    differently built ELFs of the same source.
- **Run time.** About 31k cycles/s natively (CI) and about 2.2k cycles/s
  under amd64 emulation on an M3 Max.
- **The container path problem.** Bender names a checkout directory after
  the absolute repository path. `docker-compose.yml` mounts the repository
  at `/app`, so checkouts created on the host are treated as stale in the
  container. Bender removes them and re-clones, and the re-clone fails on a
  macOS bind mount with git's "hardlink different from source" error.

## Goals / Non-Goals

**Goals:**

- One command per side:
  - `make ig-sim-verilator-bench [BENCH_ELF_DIR=…]` produces a result set;
  - `scripts/sha3_crosscheck.py` compares two result sets.

  Both run with no manual log editing and no timeout overrides.
- A pass criterion that is strict where the simulators must agree
  (instructions) and tolerant where they legitimately differ (cycles), with
  both tolerances justified in the report.
- A local container setup where the host-checkout workaround in the
  Verilator README actually works.

**Non-Goals:**

- **Finding why the simulators diverge.** The cause of the first cycle
  divergence between them (JTAG/SBA poll phase versus X initialisation) is
  out of scope. The cross-check measures the effect and does not explain it.
- **Bit-exact agreement.** Neither changing the testbench to make cycles
  match exactly, nor changing the benchmark programs, is in scope.
- **A CI job.** Even on a native runner the pair takes about 25 min. A
  dispatch-only job can be added later.
- **The thesis text.** It lives in a separate repository.
- **Fixing the buildroot submodule URL.** That is already handled per
  environment (AGENTS.md, CI `GIT_CONFIG_*`). This change only documents it
  in the Verilator README.

## Decisions

### D1. One target runs both programs in parallel and aggregates their verdicts

`ig-sim-verilator-bench` depends on `$(VERILATOR_MODEL)`. Its recipe works
like this:

- It starts both programs on the model binary directly with plusargs, in
  the background. It does not call `ig-sim-verilator` recursively.
- Each program's stdout and stderr go to `$(BENCH_OUT)/<test>/run.log`, and
  its exit code and wall-clock time go to a status file.
- It waits for both, writes the MANIFEST, and exits non-zero if either
  status is non-zero.

Running inside one recipe keeps the parallelism without depending on `-j`.
Aggregating at the end means a failing program still leaves both logs
(spec: "A failing benchmark fails the target").

*Alternative:* per-program Make rules with `make -j2`. Rejected because
without `-j` the pair runs serially, doubling a multi-hour local run, and
because Make's stop-on-first-error would lose the second log.

### D2. Per-program cycle budgets about 2× the measured length

The budgets are `BENCH_TIMEOUT_sha3_bench ?= 60000000` and
`BENCH_TIMEOUT_sha3_bench_long ?= 40000000`, both overridable. The CI smoke
runs use about 5×. That is too much here: under emulation a hung run would
burn about 6 extra hours before timing out. 2× still leaves room for normal
growth of the programs.

### D3. ELF directory is a variable; the ELFs are checked before simulating

`BENCH_ELF_DIR ?= $(IG_ROOT)/sw/tests`. The recipe checks that both
`sha3_bench.spm.elf` and `sha3_bench_long.spm.elf` exist and fails before
simulating if either is missing. The ELF directory is not a prerequisite of
the model, so changing it never rebuilds the model.

### D4. Output directory and MANIFEST mirror the Xcelium bundle

`BENCH_OUT ?= $(IG_ROOT)/target/verilator/out/bench`.
`target/verilator/out/` is added to `.gitignore`.

The MANIFEST uses the Xcelium bundle's `key: value` layout, so
`sha3_eval.py`'s existing provenance printer shows it unchanged:

- `commit`, `commit_date`, `working_tree`, `bender_lock_sha` and `host`,
  as in the bundle;
- `simulator: verilator <version>`;
- `elf_dir`;
- per test, its cycle budget, wall-clock seconds and exit code;
- then a `tests:` section listing `<elf>  sha256=<hex>`, in the bundle's
  exact format.

The cross-check compares these hashes with the reference MANIFEST's.

### D5. The cross-check imports `sha3_eval` instead of duplicating it

`scripts/sha3_crosscheck.py` adds `scripts/` to `sys.path` and imports
`read_inputs`, `parse`, `fits_for`, `table_one` and `crossovers` from
`sha3_eval`. The derived figures are therefore computed by exactly the code
behind the reported results, and the spike showed that code reproduces the
thesis's ch4 table from the Xcelium logs.

Usage:

```text
scripts/sha3_crosscheck.py --ref <dir|tar.gz>... --test <dir|tar.gz>... \
    [--cycle-tol 5.0] [--speedup-tol 2.0] [--out docs/results/sha3-verilator-crosscheck.md]
```

The script works in these steps:

1. **Split by regime.** Logs are split by the `REGIME` line, and each regime
   is parsed separately. `parse` refuses mixed regimes, so it is called once
   per group. A regime present on only one side is an error.
2. **Check coverage.** If the two sides do not report the same set of
   (variant, implementation, bytes) points, the script fails before
   comparing (spec: "Result sets that do not cover the same points are
   refused"). `parse` already raises on a `MISMATCH` line.
3. **Compare points.** `minstret` must be equal. The relative `mcycle`
   difference must be at most `--cycle-tol`.
4. **Compare speedups.** For the warm regime, the per-variant speedups from
   `table_one` are averaged over the four variants, as the thesis does, for
   each (ISE, baseline) pair, for short and long inputs. The relative
   difference must be at most `--speedup-tol`.
5. **Compare crossovers.** For the uncached regime, each crossover's
   measured bracket (the last point where the ISE is cheaper, the first
   where the MMIO is cheaper) must be identical.
6. **Report and exit.** It writes the Markdown report:
   - the verdict and both tolerances with their justification;
   - whether the ELF hashes match;
   - per-point, speedup and crossover tables;
   - both MANIFESTs.

   It exits 0 only if everything passes.

*Alternative:* a `--compare` mode inside `sha3_eval.py`. Rejected: the
script already carries the evaluation report, and a separate entry point
keeps that report's behaviour untouched.

### D6. Tolerances: 5 % per cycle point and 2 % per averaged speedup

These are the defaults, and they are stated in the report.

| Tolerance | Observed in the spike | Why this value |
|---|---|---|
| Per cycle point | Max 3.01 % | Xcelium alone varies about 3 % between builds of the same source, so the simulators' disagreement is no larger than the measurement's own sensitivity. 5 % leaves margin above both. |
| Per averaged speedup | Max 1.39 % | 2 % is under one unit at every reported speedup above 50×. |

The tolerances bound disagreement between the simulators. They are not
claims about the accuracy of the figures. The spec caps them at 5 % and 2 %,
so a user can tighten them but cannot loosen them past what the thesis claim
can carry.

*Alternative:* a bit-exact diff. Rejected because it fails on every run,
for a reason that comes from the testbench, not the design.

### D7. Mount the repository at its host path

`use-docker.sh` records `REPO_DIR="$(pwd)"` before its `cd docker` step and
passes it to `docker-compose`. `docker-compose.yml` uses
`${REPO_DIR}:${REPO_DIR}`, `working_dir: ${REPO_DIR}`, and
`${REPO_DIR}/docker` for the existing anonymous volume that hides
`docker/`. Nothing else in the repository refers to `/app`.

*Alternatives:*

- Keep `/app` and only document the workaround. Rejected because the
  documented "check out on the host first" workaround cannot work under
  `/app`.
- Make Bender clone with `--no-hardlinks`. Rejected because Bender exposes
  no such option.

### D8. The generated report replaces the spike's hand-written one

`docs/results/sha3-verilator-crosscheck.md` is generated by D5 from:

- the `b1fa596` Xcelium results (`runP`);
- a Verilator run of that bundle's ELFs.

`docs/results/verilator-cycle-crosscheck.md` is removed. Its discussion of
causes (the event-driven replacement LFSR and the Xcelium spread between
builds) moves into a short "Simulator cross-check" section of the
hand-maintained `docs/results/sha3-evaluation.md`, which links to the
generated report. A generator should not carry fixed prose about one
particular run's causes.
Neither raw result set is committed, consistent with the Xcelium results.
The report's MANIFEST section records where each came from.

## Risks / Trade-offs

- **[Risk]** Comparing ELFs built separately for each simulator moves the
  `opt64` cycle counts by code layout alone, which can exceed the tolerance.
  → The report flags any ELF-hash mismatch next to the verdict. The README
  and the Appendix F guidance say to compare the same ELFs (`BENCH_ELF_DIR`
  pointing at the bundle's `elf/`).
- **[Risk]** A future RTL or program change could push a point past 5 % for
  a legitimate reason.
  → The failure names the point. The fix is to re-run both simulators on
  the new ELFs, not to loosen the tolerance beyond the spec cap.
- **[Trade-off]** Run time: about 25 min natively, about 6 h emulated on
  Apple silicon.
  → The README states both and recommends a Linux amd64 host. Nothing gates
  on it.
- **[Risk]** Moving the container mount changes the shell's working
  directory for current `use-docker.sh` users.
  → It is the same tree at a different path, and no repository file
  hardcodes `/app`.
- **[Risk]** `docker-compose` without `REPO_DIR` set (run directly instead
  of through `use-docker.sh`) would mount an empty path.
  → `docker-compose.yml` uses `${REPO_DIR:?run ./use-docker.sh}` so it fails
  with a clear message.

## Migration Plan

There is nothing to migrate. Existing `obj_dir` models keep working, and the
new target is additive. If the `use-docker.sh` change has to be reverted,
the Verilator README falls back to the explicit `docker run -v $PWD:$PWD`
form.
