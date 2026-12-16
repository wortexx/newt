#!/usr/bin/env python3
# Copyright 2026 Kyiv School of Economics.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
"""Cross-check two SHA-3 benchmark result sets (openspec change
verilator-bench-crosscheck; spec sha3-evaluation, "Open-simulator cross-check
of the cycle counts" and "Derived figures agree between simulators").

Normally the reference is the Xcelium results behind the reported figures and
the test is a Verilator run (`make ig-sim-verilator-bench`) of the same ELFs.
Each side is one or more results directories or archives, read exactly as
scripts/sha3_eval.py reads them; its parsing, fits, Table I and crossover code
is imported, so the derived figures are computed by the code behind the
reported results.

Checks, per cache regime (warm `sha3_bench`, uncached `sha3_bench_long`):
  - both sides cover the same (variant, implementation, bytes) points and
    report no digest mismatch, else the inputs are refused (exit 2);
  - retired instructions (minstret) are identical at every point;
  - cycles (mcycle) differ by at most --cycle-tol percent at every point;
  - warm: every ISE-over-baseline speedup, averaged over the four variants as
    the thesis reports it, differs by at most --speedup-tol percent (short and
    long inputs);
  - uncached: every ISE-versus-MMIO crossover falls between the same measured
    points, with the same arm cheaper on each side.
The tolerances bound disagreement between the simulators; they are capped at
5 % and 2 % by the spec. Exit 0 if every check passes, 1 if any fails.

Usage:
  scripts/sha3_crosscheck.py --ref RESULTS... --test RESULTS... \\
      [--cycle-tol 5] [--speedup-tol 2] [--out docs/results/sha3-verilator-crosscheck.md]
"""

import argparse
import io
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sha3_eval as ev  # noqa: E402

CYCLE_TOL_CAP = 5.0
SPEEDUP_TOL_CAP = 2.0
ELF_RE = re.compile(r"^\s*-\s+(\S+\.elf)\s+sha256=([0-9a-f]+)", re.M)


class CheckError(Exception):
    """Inputs that cannot be compared (spec: refused without comparing)."""


def regime_of(text):
    m = ev.REGIME_RE.search(text)
    return m.group(1) if m else "cached"


def load(paths, side):
    """Return ({regime: (calib, points)}, [MANIFEST texts]) for one side."""
    try:
        logs, manifests = ev.read_inputs(paths)
    except ev.EvalError as e:
        raise CheckError(f"{side}: {e}")
    groups = {}
    for src, text in logs:
        groups.setdefault(regime_of(text), []).append((src, text))
    out = {}
    for regime, group in groups.items():
        try:
            calib, points, _ = ev.parse(group)
        except ev.EvalError as e:
            # Includes a digest MISMATCH line and a log without RESULT lines.
            raise CheckError(f"{side} ({regime}): {e}")
        out[regime] = (calib, points)
    if not out:
        raise CheckError(f"{side}: no run.log found")
    return out, manifests


def point_map(points):
    return {(v, impl, b): (c, i) for (v, impl), pts in points.items() for b, c, i in pts}


def check_coverage(ref, test):
    if set(ref) != set(test):
        raise CheckError(f"cache regimes differ: ref {sorted(ref)}, test {sorted(test)}")
    for regime in ref:
        r, t = point_map(ref[regime][1]), point_map(test[regime][1])
        only_r, only_t = sorted(set(r) - set(t)), sorted(set(t) - set(r))
        if only_r or only_t:
            fmt = lambda ks: ", ".join(f"SHA3-{v} {i} {b} B" for v, i, b in ks[:5]) + (  # noqa: E731
                f" (+{len(ks) - 5} more)" if len(ks) > 5 else "")
            msg = [f"{regime}: the result sets do not cover the same points"]
            if only_r:
                msg.append(f"only in ref: {fmt(only_r)}")
            if only_t:
                msg.append(f"only in test: {fmt(only_t)}")
            raise CheckError("; ".join(msg))


def compare_points(ref_pts, test_pts, tol):
    """Rows (v, impl, bytes, c_ref, c_test, pct, i_ref, i_test, verdict); failures."""
    r, t = point_map(ref_pts), point_map(test_pts)
    rows, fails = [], []
    for k in sorted(r):
        (cr, ir), (ct, it) = r[k], t[k]
        if cr:
            pct = (ct - cr) / cr * 100.0
        else:  # a zero reference count only matches zero
            pct = 0.0 if ct == 0 else float("inf")
        bad = []
        if ir != it:
            bad.append("instructions differ")
        if abs(pct) > tol:
            bad.append(f"cycles {pct:+.2f} % beyond ±{tol:g} %")
        rows.append((*k, cr, ct, pct, ir, it, "; ".join(bad) or "ok"))
        if bad:
            fails.append(f"SHA3-{k[0]} {k[1]} {k[2]} B: " + "; ".join(bad)
                         + f" (cycles {cr:,} vs {ct:,}, instructions {ir:,} vs {it:,})")
    return rows, fails


def mean_speedups(fits):
    """{(ise, sw): (short, long)}: ISE-over-baseline speedup averaged over the
    variants, as the thesis's ch4 table reports it."""
    by = {(v, i): (s, l) for v, i, s, _, l, _ in ev.table_one(fits)}
    out = {}
    for ise in ev.ISE_IMPLS:
        for sw in ev.SW_IMPLS:
            vs = [v for v in ev.VARIANTS if (v, ise) in by and (v, sw) in by]
            if vs:
                out[(ise, sw)] = tuple(
                    sum(by[(v, sw)][k] / by[(v, ise)][k] for v in vs) / len(vs) for k in (0, 1))
    return out


def crossover_brackets(fits):
    """{(ise, mmio): (first, [(predicted blocks, who, bracket)])}. bracket is
    (lo, cheaper at lo, hi, cheaper at hi) in permutations: the measured
    lengths on each side of the predicted switch (as in sha3_eval's report)."""
    rate = ev.RATE[ev.CROSSOVER_VARIANT]
    out = {}
    for ise, mmio, first, switches in ev.crossovers(fits):
        fi, fm = fits[(ev.CROSSOVER_VARIANT, ise)], fits[(ev.CROSSOVER_VARIANT, mmio)]
        ci = {b: c for b, c, _ in fi["points"]}
        cm = {b: c for b, c, _ in fm["points"]}
        both = sorted(set(ci) & set(cm))
        cheaper = lambda b: mmio if cm[b] < ci[b] else ise  # noqa: E731
        sw = []
        for n, _, who in switches:
            below = [b for b in both if ev.blocks(b, rate) < n]
            above = [b for b in both if ev.blocks(b, rate) >= n]
            br = None
            if below and above:
                lo, hi = below[-1], above[0]
                br = (ev.blocks(lo, rate), cheaper(lo), ev.blocks(hi, rate), cheaper(hi))
            sw.append((n, who, br))
        out[(ise, mmio)] = (first, sw)
    return out


def fmt_crossover(first, sw):
    if not sw:
        return f"none: `{first}` cheaper throughout"
    parts = []
    for n, who, br in sw:
        b = (f"between {br[0]} perm. (`{br[1]}`) and {br[2]} perm. (`{br[3]}`)" if br
             else "not bracketed by measurements")
        parts.append(f"`{who}` from {n} blocks, {b}")
    return "; ".join(parts)


def elf_hashes(manifests):
    """sha256 of the benchmark ELFs named in the MANIFESTs (an Xcelium bundle
    lists every test it carries; only the benchmarks matter here)."""
    out = {}
    for m in manifests:
        out.update((e, h) for e, h in ELF_RE.findall(m) if e.startswith("sha3_bench"))
    return out


def compare_speedups(regime, rfits, tfits, tol):
    """Rows (regime, ise, sw, inputs, ref, test, pct, ok) and failures."""
    rs, ts = mean_speedups(rfits), mean_speedups(tfits)
    rows, fails = [], []
    for k in sorted(set(rs) & set(ts)):
        for idx, kind in ((0, "short"), (1, "long")):
            a, b = rs[k][idx], ts[k][idx]
            pct = (b - a) / a * 100.0
            ok = abs(pct) <= tol
            rows.append((regime, *k, kind, a, b, pct, ok))
            if not ok:
                fails.append(f"{regime}: mean speedup {k[0]} over {k[1]} ({kind}) "
                             f"{a:.2f}x vs {b:.2f}x, {pct:+.2f} % beyond ±{tol:g} %")
    return rows, fails


def compare_crossovers(regime, rfits, tfits):
    """Rows (regime, ise, mmio, ref, test, same) and failures."""
    rc, tc = crossover_brackets(rfits), crossover_brackets(tfits)
    rows, fails = [], []
    for k in sorted(set(rc) | set(tc)):
        a, b = rc.get(k), tc.get(k)
        same = (a is not None and b is not None and a[0] == b[0]
                and [(w, br) for _, w, br in a[1]] == [(w, br) for _, w, br in b[1]])
        rows.append((regime, *k, a, b, same))
        if not same:
            fails.append(f"{regime}: crossover {k[0]} vs {k[1]} differs: "
                         f"ref {fmt_crossover_or_absent(a)}; test {fmt_crossover_or_absent(b)}")
    return rows, fails


def fmt_crossover_or_absent(c):
    return fmt_crossover(*c) if c else "absent"


def run_checks(args, ref, test):
    """All comparisons. Returns (sections, speed_rows, cross_rows, failures);
    a section is (regime, point rows, ref fits, test fits)."""
    sections, speed_rows, cross_rows, fails = [], [], [], []
    for regime in sorted(ref):
        rows, f = compare_points(ref[regime][1], test[regime][1], args.cycle_tol)
        fails += [f"{regime}: {x}" for x in f]
        rfits, tfits = ev.fits_for(ref[regime][1]), ev.fits_for(test[regime][1])
        sections.append((regime, rows, rfits, tfits))
        rows, f = compare_speedups(regime, rfits, tfits, args.speedup_tol)
        speed_rows += rows
        fails += f
        rows, f = compare_crossovers(regime, rfits, tfits)
        cross_rows += rows
        fails += f
    return sections, speed_rows, cross_rows, fails


def elf_note(ref_man, test_man):
    """Whether both sides ran the same benchmark ELFs, from their MANIFESTs."""
    rh, th = elf_hashes(ref_man), elf_hashes(test_man)
    if not rh and not th:
        return "unknown: no MANIFEST with ELF hashes on either side"
    if not rh or not th:
        return f"unknown: no MANIFEST with ELF hashes on the {'ref' if not rh else 'test'} side"
    common = sorted(set(rh) & set(th))
    differ = [e for e in common if rh[e] != th[e]]
    if common and not differ:
        return "identical (" + ", ".join(f"`{e}` {rh[e][:8]}…" for e in common) + ")"
    return ("**DIFFERENT**: " + ", ".join(f"`{e}` {rh[e][:8]}… vs {th[e][:8]}…" for e in differ)
            + ". Cycle counts of separately built ELFs also move with code layout; "
            "compare the same ELFs (`BENCH_ELF_DIR`) to isolate the simulators.")


def render_header(p, args, verdict, note, fails):
    p("# SHA-3 benchmark cross-check between simulators")
    p()
    p("Generated by `scripts/sha3_crosscheck.py` (change verilator-bench-crosscheck). "
      "It compares two result sets of the same benchmark programs, `ref` and `test`, "
      "with the parsing, fits, Table I and crossover code of `scripts/sha3_eval.py`.")
    p()
    p(f"- **Verdict: {verdict}**")
    p(f"- ref: {', '.join(f'`{x}`' for x in args.ref)}")
    p(f"- test: {', '.join(f'`{x}`' for x in args.test)}")
    p(f"- Benchmark ELFs: {note}")
    p("- Retired instructions: must be identical at every point.")
    p(f"- Cycles: at most ±{args.cycle_tol:g} % per point (spec cap {CYCLE_TOL_CAP:g} %).")
    p(f"- Mean speedups: at most ±{args.speedup_tol:g} % (spec cap {SPEEDUP_TOL_CAP:g} %).")
    p("- Crossovers: same measured bracket and same cheaper arm on each side.")
    p()
    p("Instruction counts show whether both runs executed the same program. Cycle counts "
      "also depend on the memory system's timing (cache refills and evictions), which two "
      "simulators of the same RTL need not reproduce cycle for cycle. The cycle tolerance "
      "bounds that disagreement; it is not a statement about the accuracy of the figures. "
      "For scale, see `docs/results/sha3-evaluation.md` (\"Simulator cross-check\").")
    p()
    if fails:
        p("## Failed checks")
        p()
        for f in fails:
            p(f"- {f}")
        p()


def render_derived(p, speed_rows, cross_rows):
    if speed_rows:
        p("## Mean speedups (Table I form, averaged over the variants)")
        p()
        p("| regime | ISE | baseline | inputs | ref | test | difference | |")
        p("|---|---|---|---|---:|---:|---:|---|")
        for regime, ise, sw, kind, a, b, pct, ok in speed_rows:
            p(f"| {regime} | {ise} | {sw} | {kind} | {a:.2f}x | {b:.2f}x | {pct:+.2f} % | "
              f"{'ok' if ok else '**FAIL**'} |")
        p()
    if cross_rows:
        p(f"## ISE-versus-MMIO crossovers (SHA3-{ev.CROSSOVER_VARIANT})")
        p()
        p("| regime | ISE | MMIO | ref | test | |")
        p("|---|---|---|---|---|---|")
        for regime, ise, mmio, a, b, same in cross_rows:
            p(f"| {regime} | {ise} | {mmio} | {fmt_crossover_or_absent(a)} | "
              f"{fmt_crossover_or_absent(b)} | {'same' if same else '**FAIL**'} |")
        p()


def render_points(p, regime, rows, rfits, tfits):
    p(f"## Per-point counts: {regime}")
    p()
    text = ev.REGIME_TEXT[regime]
    p(f"{text[0].upper()}{text[1:]}.")
    p()
    worst = max(rows, key=lambda r: abs(r[5]))
    p(f"{len(rows)} points; cycles identical at {sum(1 for r in rows if r[3] == r[4])}; "
      f"instructions identical at {sum(1 for r in rows if r[6] == r[7])}; largest cycle "
      f"difference {worst[5]:+.2f} % (SHA3-{worst[0]} {worst[1]}, {worst[2]} B).")
    p()
    p("| SHA3 | impl | bytes | cycles ref | cycles test | difference | instr ref | "
      "instr test | |")
    p("|---|---|---:|---:|---:|---:|---:|---:|---|")
    for v, impl, b, cr, ct, pct, ir, it, verdict in rows:
        p(f"| {v} | {impl} | {b:,} | {cr:,} | {ct:,} | {ct - cr:+,} ({pct:+.2f} %) | "
          f"{ir:,} | {it:,} | {'' if verdict == 'ok' else verdict} |")
    p()
    p(f"Per-block fits (`b`, cycles per block, and max residual), {regime}:")
    p()
    p("| SHA3 | impl | ref b | test b | ref residual | test residual |")
    p("|---|---|---:|---:|---:|---:|")
    for k in sorted(set(rfits) & set(tfits)):
        (_, br, rr), (_, bt, rt) = rfits[k]["cycles"], tfits[k]["cycles"]
        p(f"| {k[0]} | {k[1]} | {br:,.0f} | {bt:,.0f} | {rr:.2f} % | {rt:.2f} % |")
    p()


def render_provenance(p, ref_man, test_man):
    p("## Provenance")
    p()
    for name, mans in (("ref", ref_man), ("test", test_man)):
        p(f"{name} MANIFEST:")
        p()
        p("```")
        p(mans[0].rstrip() if mans else "(not in the inputs)")
        p("```")
        p()


def report(args, ref, test, ref_man, test_man):
    """Run every check and render the Markdown report. Returns (text, failures)."""
    sections, speed_rows, cross_rows, fails = run_checks(args, ref, test)
    out = io.StringIO()
    p = lambda s="": print(s, file=out)  # noqa: E731
    verdict = "PASS" if not fails else f"FAIL ({len(fails)} check(s))"
    render_header(p, args, verdict, elf_note(ref_man, test_man), fails)
    render_derived(p, speed_rows, cross_rows)
    for section in sections:
        render_points(p, *section)
    render_provenance(p, ref_man, test_man)
    return out.getvalue().rstrip() + "\n", fails


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0],
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ref", nargs="+", required=True,
                    help="reference results (directories or archives), e.g. Xcelium")
    ap.add_argument("--test", nargs="+", required=True,
                    help="results to check (directories or archives), e.g. Verilator")
    ap.add_argument("--cycle-tol", type=float, default=CYCLE_TOL_CAP,
                    help=f"per-point cycle tolerance in %% (default and cap {CYCLE_TOL_CAP:g})")
    ap.add_argument("--speedup-tol", type=float, default=SPEEDUP_TOL_CAP,
                    help=f"mean-speedup tolerance in %% (default and cap {SPEEDUP_TOL_CAP:g})")
    ap.add_argument("--out", help="write the Markdown report here (default: stdout)")
    a = ap.parse_args(argv)
    if not 0 <= a.cycle_tol <= CYCLE_TOL_CAP:
        ap.error(f"--cycle-tol must be between 0 and {CYCLE_TOL_CAP:g} (spec cap)")
    if not 0 <= a.speedup_tol <= SPEEDUP_TOL_CAP:
        ap.error(f"--speedup-tol must be between 0 and {SPEEDUP_TOL_CAP:g} (spec cap)")
    try:
        ref, ref_man = load(a.ref, "ref")
        test, test_man = load(a.test, "test")
        check_coverage(ref, test)
        text, fails = report(a, ref, test, ref_man, test_man)
    except (CheckError, ev.EvalError) as e:
        print(f"sha3_crosscheck: refused: {e}", file=sys.stderr)
        return 2
    if a.out:
        Path(a.out).write_text(text)
        print(f"sha3_crosscheck: wrote {a.out}")
    else:
        sys.stdout.write(text)
    for f in fails:
        print(f"sha3_crosscheck: FAIL {f}", file=sys.stderr)
    print(f"sha3_crosscheck: {'PASS' if not fails else 'FAIL'}", file=sys.stderr)
    return 0 if not fails else 1


if __name__ == "__main__":
    sys.exit(main())
