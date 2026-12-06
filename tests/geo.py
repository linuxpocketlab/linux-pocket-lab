# SPDX-License-Identifier: GPL-3.0-or-later
"""Layout check, run INSIDE the VM by tests/smoke.sh (`python3 - EXPRESSION < geo.py`).
Exit 0 if EXPRESSION becomes true within 10 s. Names (logical px): H = height of the
built-in output; ws["1"], ws["web"] = workspace rects (None until it exists); other =
[(workspace height, output height)] of other outputs; b = the browser window
{x, y, width, height, workspace, visible} or None."""
import glob, json, os, subprocess, sys, time

env = dict(os.environ, SWAYSOCK=sorted(glob.glob(f"/run/user/{os.getuid()}/sway-ipc.*.sock"))[-1])


def msg(kind):
    return json.loads(subprocess.check_output(["swaymsg", "-r", "-t", kind], env=env))


def state():
    internal = subprocess.check_output(["phonectl", "display", "internal"], env=env, text=True).strip()
    outs = {o["name"]: o["rect"]["height"] for o in msg("get_outputs") if o.get("active")}
    spaces = msg("get_workspaces")
    ws = {"1": None, "web": None} | {w["name"]: w["rect"] for w in spaces if w["output"] == internal}
    other = [(w["rect"]["height"], outs[w["output"]]) for w in spaces
             if w["output"] != internal and w["visible"]]
    browser, stack = None, [(msg("get_tree"), None)]
    while stack:
        n, name = stack.pop()
        name = n.get("name") if n.get("type") == "workspace" else name
        if n.get("app_id") == "lpl-browser":
            browser = n["rect"] | {"workspace": name, "visible": n.get("visible")}
        stack += [(c, name) for c in n.get("nodes", []) + n.get("floating_nodes", [])]
    return {"H": outs[internal], "ws": ws, "other": other, "b": browser}


for _ in range(40):
    s = state()
    try:
        if eval(sys.argv[1], {}, s):
            sys.exit(0)
    except (TypeError, KeyError):          # not there yet
        pass
    time.sleep(0.25)
print(f"layout: not true: {sys.argv[1]}\n{s}", file=sys.stderr)
sys.exit(1)
