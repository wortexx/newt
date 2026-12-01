#!/usr/bin/env python3
# Copyright 2026 the newt project authors.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Check that every [render.outlines.modules] key in newt.toml selects DEF
# components (change chip-artwork, design D5): a key that matches nothing would
# leave a module silently out of the annotated render.
#
#   check_outline_modules.py <newt.toml> <final.def>
#
# Matching follows ArtistIC's: a key's hierarchy components (split at '.' and
# '/') must appear consecutively in a component name, where a name component may
# carry a bus index ("gen_x[3]" matches "gen_x"). Prints each key's count; exit
# 1 if any key matches none, 2 on bad input.

import re
import sys
import tomllib


def components(value):
    value = value.lstrip("\\").replace(r"\[", "[").replace(r"\]", "]")
    return re.split(r"[./]", value)


def matches(wanted, actual):
    return any(all(a == p or a.startswith(p + "[") for a, p in zip(actual[i:], wanted))
               for i in range(len(actual) - len(wanted) + 1))


def def_components(path):
    with open(path) as f:
        for line in f:
            if line.startswith("COMPONENTS"):
                break
        else:
            raise ValueError(f"{path}: no COMPONENTS section")
        for line in f:
            if line.startswith("END COMPONENTS"):
                return
            fields = line.split()
            if len(fields) > 1 and fields[0] == "-":
                yield fields[1]


def main():
    if len(sys.argv) != 3:
        raise ValueError("usage: check_outline_modules.py <newt.toml> <final.def>")
    with open(sys.argv[1], "rb") as f:
        modules = tomllib.load(f).get("render", {}).get("outlines", {}).get("modules", {})
    if not modules:
        raise ValueError(f"{sys.argv[1]}: no [render.outlines.modules]")
    wanted = {key: components(key) for key in modules}
    counts = dict.fromkeys(modules, 0)
    # Most keys are one component: test them against each name's components,
    # without the general scan.
    single = {k: w[0] for k, w in wanted.items() if len(w) == 1}
    multi = {k: w for k, w in wanted.items() if len(w) > 1}
    total = 0
    for name in def_components(sys.argv[2]):
        total += 1
        parts = components(name)
        for key, p in single.items():
            if any(a == p or a.startswith(p + "[") for a in parts):
                counts[key] += 1
        for key, w in multi.items():
            if matches(w, parts):
                counts[key] += 1
    print(f"{total} DEF components")
    for key in modules:
        print(f"{counts[key]:>9}  {key}  ({modules[key].get('label', '')})")
    missing = [k for k, n in counts.items() if n == 0]
    for key in missing:
        print(f"ERROR: module key matches no DEF component: {key}")
    return 1 if missing else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except Exception as exc:  # bad input is 2, never "a key matches nothing" (1)
        print(f"ERROR: {type(exc).__name__}: {exc}", file=sys.stderr)
        sys.exit(2)
