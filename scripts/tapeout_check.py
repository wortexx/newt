#!/usr/bin/env python3
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
"""Check a P&R run against the tapeout-readiness criteria.

Spec `tapeout-readiness` (change refocus-on-fabricable-chip, design D3). Each
criterion is reported as met, failed or not evaluated, with the figures
behind it. The command exits 0 only when every criterion is met.

    tapeout_check.py --pnr DIR [--signoff DIR] [--run-id N] [--release TAG]
                     [--sdc FILE] [--offline]

--pnr      a downloaded `pnr-reports` artifact: reports/ and save/pnr_status.log
--signoff  a signoff-lane output: drc-full/parts.tsv and drc-summary.txt
--run-id   the P&R run, used to look up its commit and that commit's fast lane
--release  the GitHub release that retains the run's GDS and reports
--sdc      the timing constraints to check (default: the repository's)
--offline  do not query GitHub: function and retention are not evaluated

Nothing is re-run: the check reads the runs' own reports and status files.
"""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

MET, FAILED, NOT_EVALUATED = "met", "failed", "not evaluated"
REPO = Path(__file__).resolve().parent.parent
DEFAULT_SDC = REPO / "target/ihp13/openroad/src/basilisk.sdc"
# Fast-lane jobs the functional criterion requires (spec "The candidate's
# sources pass the functional check"): the SoC simulation, which runs the
# coprocessor's known-answer program, and the unit testbenches.
FUNCTIONAL_JOBS = ("sim-soc", "sim-unit")
EXCEPTION_RE = re.compile(r"^\s*(set_false_path|set_multicycle_path|set_max_delay|"
                          r"set_min_delay|set_disable_timing|set_clock_groups)\b")


def status_rows(pnr: Path) -> list[list[str]]:
    path = pnr / "save" / "pnr_status.log"
    if not path.is_file():
        raise SystemExit(f"tapeout_check: {path} not found (is --pnr a pnr-reports artifact?)")
    return [line.split() for line in path.read_text().splitlines() if line.strip()]


def row(rows, stage):
    """Last status row for a stage, or None."""
    found = [r for r in rows if r and r[0] == stage]
    return found[-1] if found else None


def kv(fields):
    return dict(f.split("=", 1) for f in fields if "=" in f)


# --- timing ------------------------------------------------------------------

def sdc_findings(sdc: Path) -> tuple[list[str], str]:
    """Undocumented timing exceptions, and a description of the period.

    An exception is documented when a comment precedes it, looking back over
    other exceptions, continuation lines and the loop or `set` lines of the
    same block. A blank line, or any other code, ends the search.
    """
    lines = sdc.read_text().splitlines()
    undocumented = []
    for i, line in enumerate(lines):
        if not EXCEPTION_RE.match(line):
            continue
        documented = False
        j = i - 1
        while j >= 0:
            prev = lines[j].strip()
            if prev.startswith("#"):
                documented = True
                break
            if not prev:
                break
            continuation = lines[j].rstrip().endswith("\\")
            block = re.match(r"(foreach|if|set|for|while|\}|proc)\b|\}", prev)
            if EXCEPTION_RE.match(lines[j]) or continuation or block:
                j -= 1
                continue
            break
        if not documented:
            undocumented.append(f"{sdc.name}:{i + 1}: {line.strip()[:80]}")
    periods = [(n + 1, m.group(1)) for n, l in enumerate(lines)
               if (m := re.match(r"^\s*set\s+TCK_SYS\s+(\S+)", l))]
    if len(periods) == 1:
        period = f"TCK_SYS {periods[0][1]} ns ({sdc.name}:{periods[0][0]}, set once)"
    else:
        period = f"TCK_SYS set {len(periods)} times in {sdc.name}"
        undocumented.append(period)
    literal = [f"{sdc.name}:{n + 1}" for n, l in enumerate(lines)
               if re.search(r"create_clock\s+-name\s+clk_sys\s+-period\s+[0-9]", l)]
    if literal:
        undocumented.append(f"clk_sys period written as a literal at {', '.join(literal)}")
    return undocumented, period


def worst_groups(report: Path, min_max: str) -> list[str]:
    """Violating path groups, with their worst endpoint, from the timing report.

    final_timing.tcl writes, per corner, a slack_only table (one row per path
    group) followed by the worst full path of each group: setup first, then
    hold.
    """
    slacks, endpoints, section, endpoint = [], {}, None, None
    for line in report.read_text().splitlines():
        if line.startswith("Group") and "Slack" in line:
            section = "max" if section is None else "min"
            continue
        if section != min_max:
            continue
        if line.startswith("Endpoint:"):
            endpoint = line.split(":", 1)[1].strip()
        elif line.startswith("Path Group:") and endpoint:
            endpoints.setdefault(line.split(":", 1)[1].strip(), endpoint)
        m = re.match(r"^(\S+)\s+(-?\d+\.\d+)$", line.strip())
        if m and float(m.group(2)) < 0:
            slacks.append((m.group(1), m.group(2)))
    return [f"{g} {s} ns at {endpoints.get(g, 'endpoint not reported')}" for g, s in slacks]


def check_timing(pnr: Path, rows, sdc: Path):
    findings, period = sdc_findings(sdc)
    timing = row(rows, "final-timing")
    final = row(rows, "final")
    if timing is None:
        why = ("the final stage did not complete" if final is None or final[1] != "ok"
               else "the run's final stage predates the post-route timing report")
        return NOT_EVALUATED, f"{why}; {period}" + (f"; SDC: {'; '.join(findings)}" if findings else "")
    if timing[1] != "ok":
        return NOT_EVALUATED, f"post-route timing not computed: {' '.join(timing[2:])}; {period}"
    v = kv(timing[2:])
    setup, hold = float(v["setup_slow_wns"]), float(v["hold_ff_wns"])
    detail = [f"setup slow WNS {setup:.3f} ns TNS {v['setup_slow_tns']} ns",
              f"hold ff WNS {hold:.3f} ns TNS {v['hold_ff_tns']} ns", period]
    report = pnr / "reports" / "basilisk.final.timing.rpt"
    if report.is_file():
        bad = worst_groups(report, "max") if setup < 0 else []
        bad += [f"hold {g}" for g in worst_groups(report, "min")] if hold < 0 else []
        if bad:
            detail.append("violating groups: " + ", ".join(bad))
    if findings:
        detail.append("SDC: " + "; ".join(findings))
    ok = setup >= 0 and hold >= 0 and not findings
    return (MET if ok else FAILED), "; ".join(detail)


# --- routing -----------------------------------------------------------------

def check_routing(rows):
    drt_v = row(rows, "drt-violations")
    drt_a = row(rows, "drt-antenna")
    final = row(rows, "final")
    problems, detail = [], []
    if drt_v is None or drt_v[1] == "none":
        problems.append("no router violation count")
    else:
        n = int(drt_v[1].split("=")[1])
        it = kv(drt_v[2:]).get("iterations", "?")
        detail.append(f"drt {n} violations after {it} iterations")
        if n:
            problems.append(f"drt ended with {n} violations")
    if drt_a is None or drt_a[1] == "none":
        why = " ".join(drt_a[2:]) if drt_a else "no row"
        problems.append(f"no antenna count ({why})")
    else:
        a = kv(drt_a[1:])
        detail.append(f"antenna {a.get('nets')} nets, {a.get('pins')} pins")
        if int(a.get("nets", 1)) or int(a.get("pins", 1)):
            problems.append("antenna violations remain")
    if final is None or final[1] != "ok":
        problems.append("stage final did not complete" if final is None
                        else f"stage final {final[1]}")
    drt = row(rows, "drt")
    if drt is not None and drt[1] != "ok":
        problems.append(f"stage drt {drt[1]}")
    if problems:
        return FAILED, "; ".join(problems + detail)
    return MET, "; ".join(detail)


# --- DRC ---------------------------------------------------------------------

def check_drc(signoff: Path | None):
    if signoff is None:
        return NOT_EVALUATED, "no signoff run given (fill and full DRC not run on this GDS)"
    tsv = next(iter(sorted(signoff.rglob("parts.tsv"))), None)
    summary = next(iter(sorted(signoff.rglob("drc-summary.txt"))), None)
    if tsv is None or summary is None:
        return NOT_EVALUATED, f"no parts.tsv/drc-summary.txt under {signoff}"
    lines = tsv.read_text().splitlines()
    header = lines[0].split("\t")
    parts = [dict(zip(header, l.split("\t"))) for l in lines[1:] if l.strip()]
    unfinished = [f"{p['part']} {p['status']}" for p in parts if p.get("status") != "ok"]
    text = summary.read_text()
    m = re.findall(r"^non-waived: (\d+)$", text, re.M)
    non_waived = int(m[-1]) if m else None
    unknown = re.findall(r"^waiver names an unknown rule: (.+)$", text, re.M)
    detail = [f"{len(parts)} parts, {len(parts) - len(unfinished)} finished",
              f"{non_waived if non_waived is not None else '?'} not waived"]
    problems = []
    if unfinished:
        problems.append("parts not finished: " + ", ".join(unfinished))
    if non_waived is None:
        problems.append("summary has no non-waived count")
    elif non_waived:
        problems.append(f"{non_waived} items not waived")
    if unknown:
        problems.append("unknown waiver rules: " + ", ".join(unknown))
    return (FAILED if problems else MET), "; ".join(problems + detail)


# --- function and retention (GitHub) -----------------------------------------

def gh(*args):
    res = subprocess.run(["gh", *args], capture_output=True, text=True, cwd=REPO)
    if res.returncode:
        raise RuntimeError(res.stderr.strip() or f"gh {' '.join(args)} failed")
    return res.stdout


def check_function(run_id, offline):
    if offline:
        return NOT_EVALUATED, "offline"
    if run_id is None:
        return NOT_EVALUATED, "no --run-id, so the commit is unknown"
    try:
        sha = json.loads(gh("run", "view", str(run_id), "--json", "headSha"))["headSha"]
        runs = json.loads(gh("api", f"repos/:owner/:repo/commits/{sha}/check-runs",
                             "--paginate", "--jq", "[.check_runs[]|{name,conclusion}]"))
    except (RuntimeError, json.JSONDecodeError, KeyError) as exc:
        return NOT_EVALUATED, f"GitHub query failed: {exc}"
    got = {r["name"]: r["conclusion"] for r in runs}
    missing = [j for j in FUNCTIONAL_JOBS if j not in got]
    failed = [f"{j} {got[j]}" for j in FUNCTIONAL_JOBS if j in got and got[j] != "success"]
    detail = f"commit {sha[:10]}: " + ", ".join(f"{j} {got.get(j, 'absent')}" for j in FUNCTIONAL_JOBS)
    if failed:
        return FAILED, detail
    if missing:
        return NOT_EVALUATED, detail
    return MET, detail


def check_retention(release, offline):
    if offline:
        return NOT_EVALUATED, "offline"
    if release is None:
        return NOT_EVALUATED, "no --release: the run's outputs are only in expiring artifacts"
    try:
        assets = json.loads(gh("release", "view", release, "--json", "assets"))["assets"]
    except (RuntimeError, json.JSONDecodeError, KeyError) as exc:
        return FAILED, f"release {release}: {exc}"
    names = [a["name"] for a in assets]
    gds = [n for n in names if n.endswith((".gds", ".gds.gz"))]
    reports = [n for n in names if "report" in n and n.endswith((".zip", ".tar.gz"))]
    detail = f"release {release}: {len(names)} assets"
    if not gds or not reports:
        missing = [k for k, v in (("GDS", gds), ("report bundle", reports)) if not v]
        return FAILED, f"{detail}; missing {', '.join(missing)}"
    return MET, f"{detail} ({gds[0]}, {reports[0]})"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--pnr", type=Path, required=True)
    ap.add_argument("--signoff", type=Path)
    ap.add_argument("--run-id", type=int)
    ap.add_argument("--release")
    ap.add_argument("--sdc", type=Path, default=DEFAULT_SDC)
    ap.add_argument("--offline", action="store_true")
    a = ap.parse_args()
    rows = status_rows(a.pnr)
    results = [
        ("timing", *check_timing(a.pnr, rows, a.sdc)),
        ("routing", *check_routing(rows)),
        ("drc", *check_drc(a.signoff)),
        ("function", *check_function(a.run_id, a.offline)),
        ("retention", *check_retention(a.release, a.offline)),
    ]
    run = f"run {a.run_id}" if a.run_id else str(a.pnr)
    print(f"Tapeout readiness: {run}")
    print(f"{'criterion':<11}{'result':<15}detail")
    for name, result, detail in results:
        print(f"{name:<11}{result:<15}{detail}")
    candidate = all(r == MET for _, r, _ in results)
    print("tapeout candidate: " + ("yes" if candidate else "no"))
    return 0 if candidate else 1


if __name__ == "__main__":
    sys.exit(main())
