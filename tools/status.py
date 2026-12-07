#!/usr/bin/env python3
"""Which wren-rv32 blocks are actually done?

    tools/status.py            table from the last test run (build/logs/summary.txt)
    tools/status.py --run      run scripts/run_tests.sh first (all testbenches + C programs)
    tools/status.py --quick    like --run, but NO_PROGRAMS=1 (testbenches only, faster)
    tools/status.py -v         also list testbenches, parents, TODO markers
    tools/status.py --json     machine-readable output
    tools/status.py uart gpio  only these entities

Verdicts
    done      in the fpga_top hierarchy, has its own testbench, every run passed
    covered   in the hierarchy, no own testbench, but a system testbench that contains it passed
    not run   a testbench exists but there is no result for it yet (try --run)
    untested  no testbench reaches it
    unused    not instantiated under fpga_top
    failing   a testbench that reaches it failed
    stale     (suffix) a source file under it changed after the last test run
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rtlinfo  # noqa: E402

COL = {"done": "32", "covered": "36", "not run": "33", "untested": "33", "unused": "90", "failing": "31;1", "ip": "90"}
ICON = {"done": "✔", "covered": "◐", "not run": "?", "untested": "✗", "unused": "·", "failing": "✘", "ip": "·"}


def run_tests(quick: bool) -> int:
    rtlinfo.LOG_DIR.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, LOG_DIR=str(rtlinfo.LOG_DIR))
    if quick:
        env["NO_PROGRAMS"] = "1"
    print(f"running scripts/run_tests.sh{' (NO_PROGRAMS=1)' if quick else ''} → {rtlinfo.SUMMARY.relative_to(rtlinfo.ROOT)}", flush=True)
    t0 = time.time()
    with open(rtlinfo.SUMMARY, "w") as out:
        p = subprocess.Popen(["scripts/run_tests.sh"], cwd=rtlinfo.ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        for line in p.stdout:
            out.write(line)
            out.flush()
            if line.startswith(("PASS", "FAIL", "SKIP")):
                print("  " + line.rstrip(), flush=True)
        rc = p.wait()
    print(f"done in {time.time() - t0:.0f}s\n")
    return rc


def ago(t: float | None) -> str:
    if not t:
        return "never"
    s = time.time() - t
    return f"{s / 60:.0f} min ago" if s < 5400 else f"{s / 3600:.1f} h ago" if s < 172800 else f"{s / 86400:.0f} days ago"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("only", nargs="*", help="entity names to show")
    ap.add_argument("--run", action="store_true", help="run all tests first")
    ap.add_argument("--quick", action="store_true", help="run testbenches only (NO_PROGRAMS=1) first")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("-v", "--verbose", action="store_true")
    ap.add_argument("--no-color", action="store_true")
    a = ap.parse_args()
    if a.run or a.quick:
        run_tests(a.quick and not a.run)
    d = rtlinfo.build(with_source=False)
    rows = [r for r in d["status"] if not a.only or r["entity"].lower() in {o.lower() for o in a.only}]
    if a.json:
        json.dump({"results_time": d["results_time"], "status": rows}, sys.stdout, indent=1, default=str)
        print()
        return 0
    color = sys.stdout.isatty() and not a.no_color and not os.environ.get("NO_COLOR")
    c = (lambda code, s: f"\033[{code}m{s}\033[0m") if color else (lambda code, s: s)

    print(c("1", f"wren-rv32 block status") + c("90", f"   top: {d['top']}   last test run: {ago(d['results_time'])}"))
    print()
    w = max(len(r["entity"]) for r in rows) if rows else 8
    hdr = f"  {'block':<{w}}  {'verdict':<14} {'tests':<26} {'file':<26} notes"
    print(c("90", hdr))
    count: dict[str, int] = {}
    for r in rows:
        v = r["verdict"]
        count[v] = count.get(v, 0) + 1
        runs = r["direct_runs"] or r["indirect_runs"]
        npass = sum(1 for x in runs if x["ok"])
        own = ", ".join(r["direct"][:2]) + ("…" if len(r["direct"]) > 2 else "")
        if r["direct"]:
            tests = f"{own} {npass}/{len(runs)}" if runs else own
        elif r["indirect"]:
            tests = f"via {len(r['indirect'])} system tb" + (f" {npass}/{len(runs)}" if runs else "")
        else:
            tests = "—"
        verdict = f"{ICON.get(v, ' ')} {v}" + (" stale" if r["stale"] and v not in ("untested", "unused", "ip") else "")
        notes = list(r["notes"])
        if r["git"]:
            notes.insert(0, f"git: {r['git']}")
        if r["markers"]:
            notes.append(f"{len(r['markers'])} TODO/FIXME")
        fails = [x["test"] for x in runs if not x["ok"]]
        if fails:
            notes.insert(0, "failed: " + ", ".join(sorted(set(fails))))
        print(f"  {r['entity']:<{w}}  {c(COL.get(v, '0'), f'{verdict:<14}')} {tests[:26]:<26} {c('90', r['file'][:26]):<26} {'; '.join(notes)}")
        if a.verbose:
            if r["parents"]:
                print(c("90", f"  {'':<{w}}    used by " + ", ".join(f"{p['entity']}.{p['label']}" for p in r["parents"] if p['file'].startswith('rtl'))))
            if r["indirect"]:
                print(c("90", f"  {'':<{w}}    system tbs: " + ", ".join(r["indirect"])))
            for x in runs:
                print(c("90", f"  {'':<{w}}    {'PASS' if x['ok'] else 'FAIL'} {x['test']}" + (f"  log {x['log']}" if x.get("log") and not x["ok"] else "")))
            for m in r["markers"]:
                print(c("90", f"  {'':<{w}}    {r['file']}:{m['line']}  {m['text']}"))
    print()
    summary = "  ".join(c(COL.get(k, "0"), f"{n} {k}") for k, n in sorted(count.items(), key=lambda kv: list(COL).index(kv[0]) if kv[0] in COL else 99))
    print("  " + summary)
    if not d["results_time"]:
        print(c("33", "\n  No test results yet: run `make status-run` (or tools/status.py --quick for testbenches only)."))
    elif any(r["stale"] for r in rows):
        print(c("33", "\n  Some sources changed after the last test run: `make status-run` to refresh."))
    return 1 if count.get("failing") else 0


if __name__ == "__main__":
    sys.exit(main())
