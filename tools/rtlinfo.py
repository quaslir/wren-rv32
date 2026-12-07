"""Light-weight VHDL scanner for wren-rv32.

Reads rtl/, tb/ and quartus/ip/ and returns entities, ports, instances and the
instance hierarchy, plus a per-entity "is it done?" status built from the last
test run (build/logs/summary.txt, written by `make status-run` / scripts/run_tests.sh).

Used by tools/status.py (terminal table) and tools/explorer/serve.py (web page).
It is a scanner, not a VHDL parser: it understands the subset this repository
uses (entity/port/generic, `label : entity work.x`, `signal`, `process`).
"""
from __future__ import annotations

import hashlib
import os
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_GLOBS = ["rtl/**/*.vhd", "tb/**/*.vhd", "quartus/ip/*.vhd"]
LOG_DIR = ROOT / "build" / "logs"
SUMMARY = LOG_DIR / "summary.txt"
TOP = "fpga_top"
MARKER_RE = re.compile(r"--.*\b(TODO|FIXME|XXX|WIP|HACK)\b", re.I)


# ---------------------------------------------------------------- scanning
def _strip(text: str) -> str:
    """Blank out comments and string literals, keeping offsets and newlines."""
    out = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "-" and text.startswith("--", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif c == '"':
            j = text.find('"', i + 1)
            j = n - 1 if j < 0 else j
            out.append('"' + " " * (j - i - 1) + '"')
            i = j + 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


def _paren_block(s: str, start: int) -> tuple[int, int]:
    """s[start] is '('; return (start+1, index of matching ')')."""
    depth = 0
    for i in range(start, len(s)):
        if s[i] == "(":
            depth += 1
        elif s[i] == ")":
            depth -= 1
            if depth == 0:
                return start + 1, i
    return start + 1, len(s)


def _split_top(s: str, sep: str) -> list[tuple[int, str]]:
    """Split on sep at paren depth 0; returns (offset, piece)."""
    parts, depth, last = [], 0, 0
    for i, c in enumerate(s):
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        elif c == sep and depth == 0:
            parts.append((last, s[last:i]))
            last = i + 1
    parts.append((last, s[last:]))
    return parts


def _line_of(text: str, off: int) -> int:
    return text.count("\n", 0, off) + 1


def _width(typ: str) -> int | str:
    t = typ.lower()
    if re.match(r"^\s*(std_logic|std_ulogic|bit|boolean)\s*$", t):
        return 1
    m = re.search(r"\(\s*(\d+)\s+downto\s+(\d+)\s*\)", t) or re.search(r"\(\s*(\d+)\s+to\s+(\d+)\s*\)", t)
    if m:
        a, b = int(m.group(1)), int(m.group(2))
        return abs(a - b) + 1
    m = re.search(r"\((.*)\)", typ)
    return m.group(1).strip() if m else typ.strip()


def _decls(text: str, clean: str, body_off: int, body: str, kind: str) -> list[dict]:
    """Parse `a, b : in type := x; ...` (ports) or generics."""
    res = []
    for off, piece in _split_top(body, ";"):
        if ":" not in piece:
            continue
        names, rest = piece.split(":", 1)
        rest = rest.split(":=")[0].strip()
        d = "in"
        if kind == "port":
            m = re.match(r"\s*(in|out|inout|buffer)\b\s*(.*)", rest, re.I | re.S)
            if m:
                d, rest = m.group(1).lower(), m.group(2)
        typ = " ".join(rest.split())
        default = None
        orig = text[body_off + off: body_off + off + len(piece)]
        if ":=" in orig:
            default = " ".join(orig.split(":=", 1)[1].split("--")[0].split())
        name_off = body_off + off + (len(names) - len(names.lstrip()))
        for nm in names.split(","):
            nm = nm.strip()
            if not nm:
                continue
            res.append({"name": nm, "dir": d, "type": typ, "width": _width(typ),
                        "default": default, "line": _line_of(text, name_off)})
    return res


def _assoc(text: str, body_off: int, body: str) -> list[dict]:
    res = []
    for off, piece in _split_top(body, ","):
        if "=>" not in piece:
            continue
        f, a = piece.split("=>", 1)
        actual_raw = text[body_off + off: body_off + off + len(piece)].split("=>", 1)[1]
        actual = " ".join(actual_raw.split("--")[0].split())
        res.append({"formal": f.strip(), "actual": actual, "line": _line_of(text, body_off + off + len(piece) - len(piece.lstrip()))})
    return res


ENT_RE = re.compile(r"\bentity\s+(\w+)\s+is\b(.*?)\bend\b(\s+entity)?(\s+\w+)?\s*;", re.I | re.S)
ARCH_RE = re.compile(r"\barchitecture\s+(\w+)\s+of\s+(\w+)\s+is\b", re.I)
PKG_RE = re.compile(r"\bpackage\s+(\w+)\s+is\b", re.I)
INST_RE = re.compile(r"(?m)^\s*(\w+)\s*:\s*(?:entity\s+(\w+)\.(\w+)(?:\s*\(\s*\w+\s*\))?|component\s+(\w+)|(\w+))\s*(?=(?:generic|port)\s+map)", re.I)
SIG_RE = re.compile(r"\bsignal\s+([\w\s,]+?)\s*:\s*([^;:=]+)", re.I)
PROC_RE = re.compile(r"(?m)^\s*(?:(\w+)\s*:\s*)?process\b", re.I)
USE_RE = re.compile(r"\buse\s+work\.(\w+)\.", re.I)
RESERVED = {"process", "block", "if", "for", "case", "when", "begin", "end", "generate"}


def scan_file(path: Path) -> dict:
    text = path.read_text(errors="replace")
    clean = _strip(text)
    rel = path.relative_to(ROOT).as_posix()
    info = {"file": rel, "lines": text.count("\n") + 1, "entities": [], "packages": [],
            "markers": [{"line": _line_of(text, m.start()), "text": text[m.start():text.find("\n", m.start())].strip()}
                        for m in MARKER_RE.finditer(text)],
            "uses": sorted(set(USE_RE.findall(clean)))}
    for m in PKG_RE.finditer(clean):
        info["packages"].append({"name": m.group(1), "line": _line_of(text, m.start())})
    archs = list(ARCH_RE.finditer(clean))
    for m in ENT_RE.finditer(clean):
        name, body, boff = m.group(1), m.group(2), m.start(2)
        ent = {"name": name, "file": rel, "line": _line_of(text, m.start()), "generics": [], "ports": [],
               "instances": [], "signals": [], "processes": 0, "arch": None}
        for kw in ("generic", "port"):
            k = re.search(rf"\b{kw}\s*\(", body, re.I)
            if k:
                s, e = _paren_block(clean, boff + k.end() - 1)
                ent["generics" if kw == "generic" else "ports"] = _decls(text, clean, s, clean[s:e], kw)
        arch = next((a for a in archs if a.group(2).lower() == name.lower()), None)
        if arch:
            nxt = [a.start() for a in archs if a.start() > arch.start()]
            ents_after = [e.start() for e in ENT_RE.finditer(clean) if e.start() > arch.start()]
            a_end = min(nxt + ents_after + [len(clean)])
            ab = clean[arch.start():a_end]
            ent["arch"] = {"name": arch.group(1), "line": _line_of(text, arch.start())}
            for im in INST_RE.finditer(ab):
                label = im.group(1)
                target = im.group(3) or im.group(4) or im.group(5)
                if not target or target.lower() in RESERVED or label.lower() in RESERVED:
                    continue
                inst = {"label": label, "entity": target, "line": _line_of(text, arch.start() + im.start(1)),
                        "generic_map": [], "port_map": []}
                pos = arch.start() + im.end()
                for kw in ("generic", "port"):
                    k = re.match(rf"\s*{kw}\s+map\s*\(", clean[pos:], re.I)
                    if k:
                        s, e = _paren_block(clean, pos + k.end() - 1)
                        inst["generic_map" if kw == "generic" else "port_map"] = _assoc(text, s, clean[s:e])
                        pos = e + 1
                ent["instances"].append(inst)
            for sm in SIG_RE.finditer(ab):
                for nm in sm.group(1).split(","):
                    nm = nm.strip()
                    if nm:
                        uses = len(re.findall(rf"\b{re.escape(nm)}\b", ab, re.I))
                        ent["signals"].append({"name": nm, "type": " ".join(sm.group(2).split()), "width": _width(sm.group(2)),
                                               "line": _line_of(text, arch.start() + sm.start()), "refs": uses - 1})
            ent["processes"] = len(PROC_RE.findall(ab))
        info["entities"].append(ent)
    return info


# ---------------------------------------------------------------- tests
def _run_tests_config() -> dict:
    """Read scripts/run_tests.sh for the program-test -> script mapping."""
    p = ROOT / "scripts" / "run_tests.sh"
    txt = p.read_text() if p.exists() else ""
    progs = dict(re.findall(r"program\s+(\w+)\s+(scripts/[\w./-]+)", txt))
    skip = re.search(r"SKIP=\(([^)]*)\)", txt)
    return {"programs": progs, "skip": skip.group(1).split() if skip else []}


def _script_tbs(script: str, seen=None) -> list[str]:
    seen = seen or set()
    p = ROOT / script
    if script in seen or not p.exists():
        return []
    seen.add(script)
    txt = p.read_text()
    tbs = set(re.findall(r"\b(tb_\w+?)(?:_main)?\b", txt))
    for sub in re.findall(r"(scripts/[\w.-]+\.sh)", txt):
        tbs |= set(_script_tbs(sub, seen))
    return sorted(tbs)


def read_results() -> dict:
    """Parse the last run_tests.sh summary: {'tb_alu': {'ok': True, ...}, 'prog:ctest': {...}}."""
    if not SUMMARY.exists():
        return {"time": None, "tests": {}}
    res = {}
    for line in SUMMARY.read_text(errors="replace").splitlines():
        m = re.match(r"^(PASS|FAIL)(?:\s+\(([^)]*)\))?\s+(\S+)(.*)$", line)
        if not m:
            continue
        ok, reason, name, rest = m.group(1) == "PASS", m.group(2), m.group(3), m.group(4).strip()
        log = re.search(r"\(log:\s*([^)]+)\)", rest)
        key = name
        if rest and not rest.startswith("(log"):
            key = f"{name} {rest.split('(log')[0].strip()}"
        res[key] = {"ok": ok, "reason": reason, "name": name, "log": log.group(1) if log else None}
    return {"time": SUMMARY.stat().st_mtime, "tests": res}


# ---------------------------------------------------------------- model
def _git_state() -> dict:
    try:
        out = subprocess.run(["git", "status", "--porcelain", "--", "rtl", "tb"], cwd=ROOT,
                             capture_output=True, text=True, timeout=5).stdout
    except Exception:
        return {}
    st = {}
    for line in out.splitlines():
        code, path = line[:2], line[3:].strip()
        st[path] = "new" if code == "??" else "modified" if "M" in code else code.strip()
    return st


def files() -> list[Path]:
    out = []
    for g in SRC_GLOBS:
        out += sorted(ROOT.glob(g))
    return out


def version() -> str:
    h = hashlib.sha1()
    for p in files() + [SUMMARY]:
        if p.exists():
            h.update(f"{p}:{p.stat().st_mtime_ns}".encode())
    return h.hexdigest()[:12]


def build(with_source: bool = True) -> dict:
    scanned = [scan_file(p) for p in files()]
    ents = {}
    for f in scanned:
        for e in f["entities"]:
            e["kind"] = "tb" if f["file"].startswith("tb/") else "ip" if f["file"].startswith("quartus/") else "rtl"
            ents[e["name"].lower()] = e
    by = lambda n: ents.get(n.lower())
    parents: dict[str, list] = {k: [] for k in ents}
    for e in ents.values():
        for i in e["instances"]:
            t = by(i["entity"])
            if t:
                parents[t["name"].lower()].append({"entity": e["name"], "label": i["label"], "line": i["line"], "file": e["file"]})

    def sub(name, seen=()):
        e = by(name)
        if not e or name.lower() in seen:
            return set()
        s = {e["name"]}
        for i in e["instances"]:
            s |= sub(i["entity"], seen + (name.lower(),))
        return s

    def tree(name, label=None, seen=()):
        e = by(name)
        node = {"entity": name if not e else e["name"], "label": label, "known": bool(e), "children": []}
        if e and name.lower() not in seen:
            node["children"] = [tree(i["entity"], i["label"], seen + (name.lower(),)) for i in e["instances"]]
        return node

    integrated = sub(TOP)
    cfg = _run_tests_config()
    results = read_results()
    tests = results["tests"]
    rtime = results["time"]
    git = _git_state()
    # tb entity -> result rows (direct runs + program scripts that use it)
    tb_runs: dict[str, list] = {}
    for key, r in tests.items():
        tb_runs.setdefault(r["name"].lower(), []).append({"test": key, **r})
    for prog, script in cfg["programs"].items():
        for key, r in tests.items():
            if r["name"] == prog:
                for tb in _script_tbs(script):
                    tb_runs.setdefault(tb.lower(), []).append({"test": f"{prog} ({script})", **r})
    tbs = [e for e in ents.values() if e["kind"] == "tb"]
    mtime = {f["file"]: (ROOT / f["file"]).stat().st_mtime for f in scanned}

    status = []
    for e in sorted(ents.values(), key=lambda x: (x["kind"] != "rtl", x["file"], x["name"])):
        if e["kind"] == "tb":
            continue
        n = e["name"]
        direct, indirect = [], []
        for tb in tbs:
            if any(i["entity"].lower() == n.lower() for i in tb["instances"]):
                direct.append(tb["name"])
            elif n in sub(tb["name"]):
                indirect.append(tb["name"])
        runs = lambda names: [dict(r, tb=t) for t in names for r in tb_runs.get(t.lower(), [])]
        d_runs, i_runs = runs(direct), runs(indirect)
        files_below = {by(x)["file"] for x in sub(n) if by(x)}
        stale = bool(rtime) and any(mtime.get(f, 0) > rtime for f in files_below)
        notes = []
        opens = [f"{p['entity']}.{p['label']}: {a['formal']}" for p in parents[n.lower()]
                 if by(p["entity"])["kind"] != "tb"
                 for i in by(p["entity"])["instances"] if i["label"] == p["label"]
                 for a in i["port_map"] if a["actual"].lower() == "open"]
        if opens:
            notes.append("outputs left open: " + ", ".join(sorted({o.split(': ')[1] for o in opens})))
        unused = [s["name"] for s in e["signals"] if s["refs"] <= 0]
        if unused:
            notes.append("unused signals: " + ", ".join(unused))
        sys_fail = sorted({r["tb"] for r in i_runs if not r["ok"]})
        if e["kind"] == "ip":
            verdict = "ip"
        elif any(not r["ok"] for r in d_runs) or (not d_runs and any(not r["ok"] for r in i_runs)):
            verdict = "failing"
        elif n.lower() != TOP and n not in integrated:
            verdict = "unused"
        elif not direct and not indirect:
            verdict = "untested"
        elif not d_runs and not i_runs:
            verdict = "not run"
        elif d_runs:
            verdict = "done"
        elif direct:
            verdict = "not run"
        else:
            verdict = "covered"
        status.append({"entity": n, "file": e["file"], "line": e["line"], "kind": e["kind"], "lines": next(f["lines"] for f in scanned if f["file"] == e["file"]),
                       "integrated": n in integrated or n.lower() == TOP, "parents": parents[n.lower()],
                       "direct": direct, "indirect": indirect,
                       "direct_runs": d_runs, "indirect_runs": i_runs,
                       "stale": stale, "git": git.get(e["file"]), "verdict": verdict, "notes": notes,
                       "markers": next(f["markers"] for f in scanned if f["file"] == e["file"])})

    for f in scanned:
        for pk in f["packages"]:
            r = tests.get(pk["name"])
            stale = bool(rtime) and mtime.get(f["file"], 0) > rtime
            status.append({"entity": pk["name"], "file": f["file"], "line": pk["line"], "kind": "pkg", "lines": f["lines"],
                           "integrated": any(pk["name"] in g["uses"] for g in scanned if g["file"].startswith("rtl/")),
                           "parents": [], "direct": [], "indirect": [], "direct_runs": [dict(r, tb=pk["name"], test=pk["name"])] if r else [],
                           "indirect_runs": [], "stale": stale, "git": git.get(f["file"]),
                           "verdict": ("done" if r["ok"] else "failing") if r else "untested", "notes": [], "markers": f["markers"]})

    roots = [e["name"] for e in ents.values() if e["kind"] == "rtl" and not parents[e["name"].lower()]]
    roots.sort(key=lambda r: (r != TOP, r))
    out = {"root": str(ROOT), "top": TOP, "version": version(), "generated": time.time(),
           "results_time": rtime, "files": [{k: v for k, v in f.items()} for f in scanned],
           "entities": ents, "hierarchy": [tree(r) for r in roots],
           "tb_hierarchy": [tree(t["name"]) for t in sorted(tbs, key=lambda t: t["name"])],
           "status": status, "tests": tests, "git": git}
    if with_source:
        for f in out["files"]:
            f["source"] = (ROOT / f["file"]).read_text(errors="replace")
    return out


if __name__ == "__main__":
    import json
    print(json.dumps(build(with_source=False), indent=1, default=str)[:4000])
