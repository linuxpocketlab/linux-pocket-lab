#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the 3D architecture map (docs/architecture/) against the repo.

    python3 docs/architecture/check.py              check; exit 1 on errors
    python3 docs/architecture/check.py --write      also copy ADR titles from docs/adr/ and
                                                    rewrite the data file in canonical form
    python3 docs/architecture/check.py --render [PNG]
                                                    also load index.html in headless Chrome /
                                                    Chromium and check it built the scene
                                                    (three.js comes from a CDN: needs internet);
                                                    with PNG, save a screenshot there

What it checks: the data file parses; ids are unique; every node has a known zone, layer,
group and status and a free place on its platform; edges join known nodes; listed files
and ADRs exist; the ADR titles match docs/adr/; phonectl's verbs on the map are exactly
the verbs phonectl has; the snapshot commit exists; no obvious personal data. How to
update the map: HOW-TO-UPDATE.md. Python stdlib only.
"""
import argparse
import ipaddress
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
DATA = HERE / "architecture-data.js"
PAGE = HERE / "index.html"
PHONECTL = ROOT / "image/overlay/usr/local/bin/phonectl"
ADR_DIR = ROOT / "docs/adr"
PREFIX = "window.LPL = "
WIDTH = 100                      # canonical form: inline lists/objects that fit

errors, notes = [], []


def err(msg):
    errors.append(msg)


# ---------- data file: a JS comment header, then `window.LPL = <JSON>;` ----------

def load():
    text = DATA.read_text(encoding="utf-8")
    if PREFIX not in text:
        sys.exit(f"{DATA.name}: no '{PREFIX}' line")
    head, body = text.split(PREFIX, 1)
    body = body.strip()
    if body.endswith(";"):
        body = body[:-1]
    try:
        return head, json.loads(body)
    except json.JSONDecodeError as e:
        sys.exit(f"{DATA.name}: the part after '{PREFIX}' must be strict JSON "
                 f"(double quotes, no comments, no trailing commas): {e}")


def dump(v, indent=0, col=0):
    """JSON with short lists/objects on one line, so diffs stay readable."""
    flat = json.dumps(v, ensure_ascii=False)
    if not isinstance(v, (list, dict)) or not v or col + len(flat) <= WIDTH:
        return flat
    pad = " " * (indent + 2)
    if isinstance(v, list):
        lines = [pad + dump(x, indent + 2, indent + 2) for x in v]
        return "[\n" + ",\n".join(lines) + "\n" + " " * indent + "]"
    lines = []
    for k, x in v.items():
        key = json.dumps(k, ensure_ascii=False) + ": "
        lines.append(pad + key + dump(x, indent + 2, indent + 2 + len(key)))
    return "{\n" + ",\n".join(lines) + "\n" + " " * indent + "}"


def save(head, data):
    DATA.write_text(head + PREFIX + dump(data) + ";\n", encoding="utf-8")


# ---------- the repo's facts ----------

def adr_titles():
    titles = {}
    for f in sorted(ADR_DIR.glob("[0-9][0-9][0-9][0-9]-*.md")):
        num = f.name[:4]
        if num == "0000":
            continue
        first = f.read_text(encoding="utf-8").splitlines()[0]
        m = re.match(r"#\s*\d{4}\s*[—–-]\s*(.+)", first)
        titles[num] = m.group(1).strip() if m else first.lstrip("# ").strip()
    return titles


def phonectl_verbs():
    return set(re.findall(r"^def cmd_(\w+)\(", PHONECTL.read_text(encoding="utf-8"), re.M))


def git(*args):
    try:
        r = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
    except FileNotFoundError:
        return None
    return r.stdout.strip() if r.returncode == 0 else None


# ---------- checks ----------

def check(D, write):
    for key in ("snapshot", "STATUS_INFO", "GROUPS", "FLOWS", "ADRS", "zones", "phonectl",
                "nodes", "edges", "views"):
        if key not in D:
            err(f"top level: '{key}' missing")
    if errors:
        return

    # snapshot: the commit the map describes
    snap = D["snapshot"]
    commit = snap.get("commit", "")
    if git("rev-parse", "--git-dir") is not None:
        if git("rev-parse", "--verify", "--quiet", f"{commit}^{{commit}}") is None:
            err(f"snapshot.commit '{commit}' is not a commit in this repo")
        else:
            behind = git("rev-list", "--count", f"{commit}..HEAD")
            notes.append(f"snapshot {snap.get('date')} at {commit}: {behind} commit(s) since")

    # ADR titles come from docs/adr/
    real = adr_titles()
    if D["ADRS"] != real:
        if write:
            D["ADRS"] = real
            notes.append("ADRS updated from docs/adr/")
        else:
            missing = sorted(set(real) - set(D["ADRS"]))
            changed = sorted(k for k in real if k in D["ADRS"] and D["ADRS"][k] != real[k])
            extra = sorted(set(D["ADRS"]) - set(real))
            err(f"ADRS differ from docs/adr/ (missing {missing}, changed {changed}, "
                f"unknown {extra}): run with --write")

    zones, stack = D["zones"], D["zones"].get("stack", {})
    layers = stack.get("layers", [])
    for i, L in enumerate(layers):
        if L.get("group") not in D["GROUPS"]:
            err(f"stack layer {i}: unknown group {L.get('group')!r}")
    for key, z in zones.items():
        if key != "stack" and z.get("group") not in D["GROUPS"]:
            err(f"zone {key}: unknown group {z.get('group')!r}")

    PC = D["phonectl"]
    ids, places = {"phonectl"}, {}
    for n in D["nodes"]:
        nid = n.get("id", "?")
        for f in ("id", "zone", "at", "group", "status", "title", "summary"):
            if f not in n:
                err(f"node {nid}: '{f}' missing")
        if nid in ids:
            err(f"node {nid}: duplicate id")
        ids.add(nid)
        if n.get("zone") not in zones:
            err(f"node {nid}: unknown zone {n.get('zone')!r}")
            continue
        if n.get("group") not in D["GROUPS"]:
            err(f"node {nid}: unknown group {n.get('group')!r}")
        if n.get("status") not in D["STATUS_INFO"]:
            err(f"node {nid}: unknown status {n.get('status')!r}")
        if n.get("ghost") and n.get("status") != "planned":
            err(f"node {nid}: ghost (dashed) only for status 'planned'")
        layer = n.get("layer")
        if n["zone"] == "stack":
            if not isinstance(layer, int) or not 0 <= layer < len(layers):
                err(f"node {nid}: stack nodes need a layer 0..{len(layers) - 1}")
        elif layer is not None:
            err(f"node {nid}: only stack nodes have a layer")
        at = n.get("at")
        if not (isinstance(at, list) and len(at) == 2):
            err(f"node {nid}: at must be [x, z]")
            continue
        w, d = zones[n["zone"]]["size"]
        if abs(at[0]) > w / 2 or abs(at[1]) > d / 2:
            err(f"node {nid}: at {at} is off its platform ({w} x {d})")
        place = (n["zone"], layer, tuple(at))
        if place in places:
            err(f"node {nid}: same place as {places[place]} ({n['zone']}, layer {layer}, at {at})")
        places[place] = nid
        if (n["zone"] == "stack" and isinstance(layer, int) and PC["from"] <= layer <= PC["to"]
                and at == PC["at"]):
            err(f"node {nid}: at {at} is phonectl's column")
        for f in n.get("files", []):
            if not (ROOT / f.rstrip("/")).exists():
                err(f"node {nid}: file {f} doesn't exist in the repo")
        for a in n.get("adrs", []):
            if a not in real:
                err(f"node {nid}: ADR {a} doesn't exist")

    seen = set()
    for e in D["edges"]:
        if not (isinstance(e, list) and len(e) == 4):
            err(f"edge {e}: must be [from, to, label, kind]")
            continue
        a, b, _, kind = e
        for x in (a, b):
            if x not in ids:
                err(f"edge {a} -> {b}: unknown node {x}")
        if kind not in D["FLOWS"]:
            err(f"edge {a} -> {b}: unknown kind {kind!r}")
        if (a, b) in seen:
            err(f"edge {a} -> {b}: duplicate")
        seen.add((a, b))

    # phonectl's rings: exactly the verbs phonectl has
    have = phonectl_verbs()
    shown = set()
    for layer, ring in PC.get("rings", {}).items():
        if not (layer.isdigit() and PC["from"] <= int(layer) <= PC["to"]):
            err(f"phonectl ring {layer}: outside phonectl's layers {PC['from']}..{PC['to']}")
        for entry in ring.get("verbs", []):
            for part in entry.split(","):
                m = re.match(r"\s*([a-z]+)", part)
                if m:
                    shown.add(m.group(1))
    for v in sorted(shown - have):
        err(f"phonectl ring shows '{v}', but phonectl has no such verb")
    for v in sorted(have - shown):
        err(f"phonectl has the verb '{v}', but no ring shows it")

    for key, v in D["views"].items():
        if not (len(v.get("pos", [])) == 3 and len(v.get("target", [])) == 3):
            err(f"view {key}: pos and target need 3 numbers")
    if "overview" not in D["views"]:
        err("views: 'overview' missing (the start view)")

    personal_data(json.dumps(D, ensure_ascii=False))


def personal_data(text):
    """A filter, not a guarantee: the map is public."""
    if re.search(r"/home/|/Users/", text):
        err("personal data? a home directory path (/home/…)")
    # a domain ends in 2+ letters (so systemd's getty@tty1.service.d is not one)
    for m in re.finditer(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)*\.[A-Za-z]{2,}(?![\w-])(?!\.\w)", text):
        err(f"personal data? an e-mail address: {m.group(0)}")
    for m in re.finditer(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", text):
        try:
            ip = ipaddress.ip_address(m.group(0))
        except ValueError:
            continue
        if not (ip.is_loopback or ip in ipaddress.ip_network("10.66.0.0/24")):
            err(f"personal data? an IP address: {ip} (only 127.x and the USB link 10.66.0.x)")


# ---------- render in a headless browser ----------

def render(png, expected):
    browser = next((shutil.which(b) for b in ("chromium", "chromium-browser", "google-chrome",
                                              "google-chrome-stable") if shutil.which(b)), None)
    if not browser:
        err("--render: no chromium / google-chrome found")
        return
    url = PAGE.as_uri()
    with tempfile.TemporaryDirectory() as prof:
        base = [browser, "--headless=new", "--no-sandbox", "--use-angle=swiftshader",
                "--enable-unsafe-swiftshader", "--window-size=1600,1000",
                "--virtual-time-budget=8000", f"--user-data-dir={prof}"]
        r = subprocess.run(base + ["--dump-dom", url], capture_output=True, text=True, timeout=180)
        if png:
            subprocess.run(base + [f"--screenshot={Path(png).resolve()}", url],
                           capture_output=True, text=True, timeout=180)
    body = re.search(r"<body[^>]*>", r.stdout)
    tag = body.group(0) if body else ""
    bad = re.search(r'data-error="([^"]*)"', tag)
    ready = re.search(r'data-ready="(\d+)"', tag)
    if bad:
        err(f"--render: the page reported an error: {bad.group(1)}")
    elif not ready:
        err("--render: the page didn't finish building the scene (no network for the CDN?)")
    elif int(ready.group(1)) != expected:
        err(f"--render: the page built {ready.group(1)} objects, the data has {expected}")
    else:
        notes.append(f"rendered: {ready.group(1)} objects in {Path(browser).name}"
                     + (f", screenshot {png}" if png else ""))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--write", action="store_true", help="sync ADR titles, canonical formatting")
    ap.add_argument("--render", nargs="?", const="", metavar="PNG",
                    help="load the page in headless Chrome (optional screenshot)")
    a = ap.parse_args()
    head, D = load()
    check(D, a.write)
    if a.write:
        save(head, D)
        notes.append(f"wrote {DATA.relative_to(ROOT)}")
    if a.render is not None and not errors:
        render(a.render, len(D["nodes"]) + 1)
    for n in notes:
        print(n)
    for e in errors:
        print("error:", e, file=sys.stderr)
    print(f"{len(D['nodes'])} nodes, {len(D['edges'])} edges: "
          + (f"{len(errors)} error(s)" if errors else "ok"))
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
