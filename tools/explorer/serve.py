#!/usr/bin/env python3
"""Serve the wren-rv32 Signal Explorer locally, with live RTL.

    tools/explorer/serve.py              http://127.0.0.1:8730 and open the browser
    tools/explorer/serve.py --full       open straight into full-page mode
    tools/explorer/serve.py --no-open    just serve
    tools/explorer/serve.py --bundle out.html   write one self-contained HTML (RTL snapshot inlined)

Only the page files and /api/rtl, /api/version are served; nothing else from disk.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import threading
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import rtlinfo  # noqa: E402

STATIC = {"/": "index.html", "/index.html": "index.html", "/style.css": "style.css",
          "/schematic.js": "schematic.js", "/model.js": "model.js", "/app.js": "app.js", "/rtl.js": "rtl.js"}
TYPES = {".html": "text/html", ".css": "text/css", ".js": "text/javascript"}


def rev() -> str:
    try:
        h = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=rtlinfo.ROOT, capture_output=True, text=True).stdout.strip()
        dirty = subprocess.run(["git", "status", "--porcelain", "--", "rtl"], cwd=rtlinfo.ROOT, capture_output=True, text=True).stdout.strip()
        return h + ("+uncommitted" if dirty else "")
    except Exception:
        return ""


def data() -> dict:
    d = rtlinfo.build(with_source=True)
    d["rev"] = rev()
    return d


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body: bytes, ctype):
        self.send_response(code)
        self.send_header("Content-Type", ctype + "; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/api/version":
            return self.send(200, rtlinfo.version().encode(), "text/plain")
        if path == "/api/rtl":
            return self.send(200, json.dumps(data(), default=str).encode(), "application/json")
        if path in STATIC:
            f = HERE / STATIC[path]
            return self.send(200, f.read_bytes(), TYPES[f.suffix])
        self.send(404, b"not found", "text/plain")


def bundle(out: Path):
    html = (HERE / "index.html").read_text()
    html = html.replace('<link rel="stylesheet" href="style.css">', "<style>\n" + (HERE / "style.css").read_text() + "\n</style>")
    d = data()
    d["root"] = ""  # no local paths in a shared snapshot
    payload = json.dumps(d, default=str, separators=(",", ":")).replace("</", "<\\/")
    html = html.replace('<script src="schematic.js"></script>', f"<script>window.RTL_BUNDLE={payload};</script>\n<script src=\"schematic.js\"></script>")
    for js in ("schematic.js", "model.js", "app.js", "rtl.js"):
        html = html.replace(f'<script src="{js}"></script>', "<script>\n" + (HERE / js).read_text().replace("</script", "<\\/script") + "\n</script>")
    out.write_text(html)
    print(f"wrote {out} ({len(html) // 1024} KiB)")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", type=int, default=8730)
    ap.add_argument("--no-open", action="store_true")
    ap.add_argument("--full", action="store_true", help="open in full-page mode")
    ap.add_argument("--bundle", metavar="OUT", help="write a self-contained HTML file and exit")
    a = ap.parse_args()
    if a.bundle:
        return bundle(Path(a.bundle))
    for port in range(a.port, a.port + 20):
        try:
            srv = ThreadingHTTPServer(("127.0.0.1", port), H)
            break
        except OSError:
            continue
    else:
        sys.exit(f"no free port in {a.port}..{a.port + 19}")
    url = f"http://127.0.0.1:{port}/" + ("#full" if a.full else "")
    print(f"wren-rv32 Signal Explorer: {url}   (Ctrl+C to stop)")
    if not a.no_open:
        threading.Timer(0.3, lambda: webbrowser.open(url)).start()
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print()


if __name__ == "__main__":
    main()
