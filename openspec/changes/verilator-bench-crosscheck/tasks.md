# Tasks

Legend:
- **[edit]**: plain editing, checked in seconds.
- **[EDA]**: needs the `newt-eda` container (Verilator).
- **[long]**: about 25 min of simulation on a native amd64 host, or about
  6 h under emulation on Apple silicon.

Synthesis and P&R are not involved.

## 1. Container mounts the repository at its host path (D7)

- [x] 1.1 [edit] In `docker-compose.yml`, mount `${REPO_DIR:?run ./use-docker.sh}` at the same path, set `working_dir` to it, and move the `docker/` exclusion volume to `${REPO_DIR}/docker`. In `use-docker.sh`, record `REPO_DIR="$(pwd)"` before its `cd docker` and export it to `docker-compose`. Verify:
  - `REPO_DIR=$PWD docker-compose run --rm newt-eda pwd` prints the host repository path;
  - `docker-compose run --rm newt-eda true` without `REPO_DIR` fails with the "run ./use-docker.sh" message.
- [x] 1.2 [EDA] Verify host checkouts survive inside the container. Run `bender checkout` on the host, with the buildroot redirect in `GIT_CONFIG_*`, and record `ls .bender/git/checkouts | wc -l`. Then run `make ig-verilator-flist` inside the `use-docker.sh` container. The count must be unchanged and no `Checkout`/`Fetching` lines may appear.
- [x] 1.3 [edit] Update the "Known environment gotcha" section of `target/verilator/README.md` and the shell description in `docker/README.md`:
  - the host checkout works because the mount keeps the path;
  - the buildroot redirect is needed for the host checkout, with a link to AGENTS.md.

  Verify that the commands as written match the ones used in 1.2.

## 2. Benchmark run target on the Verilator lane (D1–D4)

- [x] 2.1 [edit] Add `BENCH_ELF_DIR`, `BENCH_OUT`, `BENCH_TIMEOUT_sha3_bench` (60M) and `BENCH_TIMEOUT_sha3_bench_long` (40M) to `target/verilator/verilator.mk`, with comments citing the measured 28.11M and 18.35M cycles. Add `target/verilator/out/` to `.gitignore`. Verify with `make -n ig-sim-verilator-bench`, which shows the resolved paths and budgets.
- [x] 2.2 [edit] Implement `ig-sim-verilator-bench`:
  - check that both ELFs exist;
  - run both programs in parallel on `$(VERILATOR_MODEL)`, each logging to `$(BENCH_OUT)/<test>/run.log` and recording its exit code and wall-clock seconds;
  - wait, write the MANIFEST (D4 fields, with the bundle's `tests:` line format), and exit non-zero if either program failed.

  Verify that `make ig-sim-verilator-bench BENCH_ELF_DIR=/nonexistent` exits non-zero before simulating and names the missing ELF.
- [x] 2.3 [EDA] Verify the failure path cheaply. Run `make ig-sim-verilator-bench BENCH_TIMEOUT_sha3_bench=100000 BENCH_TIMEOUT_sha3_bench_long=100000`. It must exit non-zero, and both `run.log` files and the MANIFEST (with both exit codes) must be present. Then run `python3 scripts/sha3_eval.py $(BENCH_OUT)`, which must reach parsing (a "no RESULT lines" error is expected).
  - Done: exit 2, both logs and the MANIFEST present with `exit=1` for each test (1,085 s and 1,908 s, almost all of it JTAG preload under emulation). `sha3_eval.py` stops at "no RESULT lines" before printing provenance, so the MANIFEST's readability is checked in 4.2 instead. The run also showed the summary quoted the wrong `[TB]` line (stderr is unbuffered); fixed by matching the verdict line by content.
- [x] 2.4 [edit] Document the target in `target/verilator/README.md`:
  - usage, including `BENCH_ELF_DIR` pointing at a bundle's `elf/`;
  - the output layout and MANIFEST;
  - the measured run times, native and emulated.

  Add the target to the AGENTS.md command reference. Verify that the documented command matches the Make variable names.

## 3. Cross-check script (D5, D6)

- [x] 3.1 [edit] Create `scripts/sha3_crosscheck.py` with an SPDX header (SHL-0.51) that imports `sha3_eval`'s `read_inputs`, `parse`, `fits_for`, `table_one` and `crossovers`. It must:
  - group logs by regime;
  - refuse point sets that differ, digest mismatches, and regimes present on only one side;
  - compare `minstret` exactly and `mcycle` against `--cycle-tol`.

  Verify by running it with both `--ref` and `--test` set to the `b1fa596` Xcelium results. It must exit 0 with every difference at zero.
- [x] 3.2 [edit] Add the derived comparisons:
  - warm-regime speedups averaged over the four variants, for each (ISE, baseline) pair, short and long, against `--speedup-tol`;
  - uncached-regime crossover brackets, which must be identical.

  Reject tolerances above the spec caps (5 % and 2 %). Verify the self-comparison from 3.1 again, and check that the script's averaged Xcelium speedups equal the ch4 table (for example `kperm`/`opt64` 113× and 153×, and `kperm`/`rvcrypto` 320× and 446×).
- [x] 3.3 [edit] Write the Markdown report:
  - the verdict;
  - the tolerances with their justification (D6);
  - whether the ELF hashes match, from both MANIFESTs;
  - per-point, speedup and crossover tables;
  - both provenance blocks.
- [x] 3.4 [edit] Verify the four failure scenarios from the `sha3-evaluation` delta. Use copies of the Xcelium logs in a temp directory, edited to:
  - change one `minstret` value;
  - push one `mcycle` value 6 % out;
  - drop one RESULT line;
  - add a `MISMATCH` line.

  Each must exit non-zero and name the point. `--cycle-tol 6` must be rejected.

## 4. Generated cross-check report (D8)

- [x] 4.1 [EDA][long] Run `make ig-sim-verilator-bench BENCH_ELF_DIR=<extracted newt-xrun-b1fa596>/elf` and confirm the MANIFEST's ELF hashes equal the bundle's: `sha3_bench` `dd757dfe…`, `sha3_bench_long` `55a9ce93…`. The spike's logs may be reused only if they are still available and the target's MANIFEST is added to them.
- [x] 4.2 [edit] Generate `docs/results/sha3-verilator-crosscheck.md` with `scripts/sha3_crosscheck.py --ref <runP results> --test $(BENCH_OUT)`. Verify:
  - it exits 0;
  - its figures agree with the spike's (`opt64` maximum point difference 3.01 %, `kperm`/`opt64` averages 112× and 155×, crossovers at 64 and 15 blocks).
  - Done: run in `target/verilator/out/bench-b1fa596/` (3 h 57 min and 2 h 40 min under emulation, both `exit=0`, ELF hashes equal the bundle's). The report exits 0 with the spike's figures (111.97×, 154.75×; brackets 64 and 15). `sha3_eval.py` prints the MANIFEST unchanged when given one regime's run directory together with the MANIFEST; on the whole output directory it refuses the mixed regimes, as it does for the Xcelium results.
- [x] 4.3 [edit] Remove `docs/results/verilator-cycle-crosscheck.md`. Add a "Simulator cross-check" section to `docs/results/sha3-evaluation.md` covering:
  - what matched exactly and what fell within tolerance;
  - why cycles differ (event-driven replacement LFSRs, divergence that cascades through speculative fetch, the Xcelium spread between builds);
  - a link to the generated report.

  Verify that no file still links to the removed doc (`git grep verilator-cycle-crosscheck`).

## 5. Integration

- [x] 5.1 [edit] Run `openspec validate verilator-bench-crosscheck --strict`. Confirm `git status` shows no committed result logs or build output, only the intended sources, docs and the generated report.

## Workflow follow-up

- Update the thesis outside this repository: ch3 Evaluation Method (lines 1771–1772), the "Using Xcelium…" paragraph (lines 1671–1679), and Appendix F (a Verilator row, an alternative step 3, and the two ELF hashes). Base the edits on `docs/results/sha3-verilator-crosscheck.md`.
- Archive the change after review.
