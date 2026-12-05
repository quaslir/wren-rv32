#!/usr/bin/env python3
import argparse
import concurrent.futures as cf
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mutants import BLOCKS

ROOT = Path(__file__).resolve().parent.parent


def ghdl_cmds(work, tb, generics, stop):
    g = " ".join("-g%s=%s" % kv for kv in generics.items())
    return (
        "nice -n 19 ghdl -m --std=08 --workdir={w} {tb} >/dev/null && "
        "nice -n 19 ghdl -r --std=08 --workdir={w} {tb} {g} --ieee-asserts=disable --assert-level=warning --stop-time={s} "
    ).format(w=work, tb=tb, g=g, s=stop)


def run_test(d, test, timeout):
    work = d / "work"
    if test.get("cmd"):
        cmd = test["cmd"]
    else:
        cmd = ghdl_cmds(work, test["tb"], test.get("generics", {}), test.get("stop", "100ms"))
    try:
        p = subprocess.run(cmd, shell=True, cwd=d, capture_output=True, text=True, timeout=timeout,
                           env=dict(os.environ, ROOT=str(ROOT)))
    except subprocess.TimeoutExpired:
        return "timeout", ""
    out = p.stdout + p.stderr
    if p.returncode != 0:
        return "fail", out
    if "simulation stopped by --stop-time" in out:
        return "stop-time", out
    return "pass", out


def first_error(out):
    for line in out.splitlines():
        if "ERROR" in line:
            return line.strip()[:220]
    for line in out.splitlines():
        if "error" in line or "failure" in line or "FAIL" in line:
            return line.strip()[:200]
    return out.strip().splitlines()[-1][:200] if out.strip() else ""


def prepare(edits, base):
    d = Path(tempfile.mkdtemp(prefix="mut_", dir=base))
    for sub in ("rtl", "tb", "sw"):
        shutil.copytree(ROOT / sub, d / sub, ignore=shutil.ignore_patterns("*.o", "*.elf", "*.bin"))
    for path, old, new in edits:
        f = d / path
        s = f.read_text()
        n = s.count(old)
        if n != 1:
            shutil.rmtree(d)
            return None, "edit matches %d times in %s: %r" % (n, path, old[:60])
        f.write_text(s.replace(old, new))
    (d / "work").mkdir()
    r = subprocess.run("nice -n 19 ghdl -i --std=08 --workdir=work rtl/*/*.vhd tb/*/*.vhd", shell=True, cwd=d,
                       capture_output=True, text=True)
    if r.returncode != 0:
        shutil.rmtree(d)
        return None, "analysis: " + first_error(r.stdout + r.stderr)
    return d, ""


def run_mutant(block, mid, desc, edits, tests, base, timeout, keep):
    d, err = prepare(edits, base)
    if d is None:
        return (mid, desc, "invalid", err)
    try:
        for t in tests:
            res, out = run_test(d, t, timeout)
            if res != "pass":
                return (mid, desc, "killed", "%s: %s (%s)" % (t["name"], res, first_error(out)))
        return (mid, desc, "survived", "")
    finally:
        if not keep:
            shutil.rmtree(d, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("blocks", nargs="*")
    ap.add_argument("-j", type=int, default=2)
    ap.add_argument("--timeout", type=int, default=600)
    ap.add_argument("--keep", action="store_true")
    ap.add_argument("--only", default="")
    a = ap.parse_args()
    base = Path(os.environ.get("MUT_DIR", tempfile.gettempdir()))
    base.mkdir(parents=True, exist_ok=True)
    blocks = a.blocks or list(BLOCKS)
    total_bad = 0
    for b in blocks:
        spec = BLOCKS[b]
        tests = spec["tests"]
        d, err = prepare([], base)
        if d is None:
            print("baseline for %s does not analyze: %s" % (b, err))
            return 2
        for t in tests:
            res, out = run_test(d, t, a.timeout)
            if res != "pass":
                print("baseline %s fails on unmutated RTL: %s %s" % (t["name"], res, first_error(out)))
                print(out[-3000:])
                return 2
        shutil.rmtree(d, ignore_errors=True)
        muts = [m for m in spec["mutants"] if not a.only or m[0] in a.only.split(",")]
        with cf.ThreadPoolExecutor(max_workers=a.j) as ex:
            futs = [ex.submit(run_mutant, b, m[0], m[1],
                              [e if len(e) == 3 else (spec["file"], e[0], e[1]) for e in m[2]],
                              tests, base, a.timeout, a.keep) for m in muts]
            rows = [f.result() for f in futs]
        killed = sum(1 for r in rows if r[2] == "killed")
        surv = [r for r in rows if r[2] == "survived"]
        inval = [r for r in rows if r[2] == "invalid"]
        print("\n## %s (%s): killed %d / %d" % (b, spec["file"], killed, len(rows) - len(inval)))
        print("| mutant | description | result | detail |")
        print("|---|---|---|---|")
        for r in rows:
            print("| %s | %s | %s | %s |" % (r[0], r[1], r[2], r[3].replace("|", "/")))
        total_bad += len(surv) + len(inval)
    return 1 if total_bad else 0


if __name__ == "__main__":
    sys.exit(main())
