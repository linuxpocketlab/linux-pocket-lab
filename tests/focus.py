# SPDX-License-Identifier: GPL-3.0-or-later
"""Focus check, run INSIDE the VM by tests/smoke.sh (`python3 - EXPRESSION < focus.py`).
Exit 0 if EXPRESSION becomes true within 5 s. Names: ws[NAME] = sway's workspace node
({} if it doesn't exist); walk(node) = the node and everything below it."""
import glob, json, os, subprocess, sys, time

env = dict(os.environ, SWAYSOCK=sorted(glob.glob(f"/run/user/{os.getuid()}/sway-ipc.*.sock"))[-1])


def walk(n):
    if n:
        yield n
        for c in n.get("nodes", []) + n.get("floating_nodes", []):
            yield from walk(c)


for _ in range(20):
    tree = json.loads(subprocess.check_output(["swaymsg", "-r", "-t", "get_tree"], env=env))
    ws = {"1": {}, "web": {}} | {n["name"]: n for n in walk(tree) if n.get("type") == "workspace"}
    if eval(sys.argv[1], {"ws": ws, "walk": walk}):
        sys.exit(0)
    time.sleep(0.25)
print(f"focus: not true: {sys.argv[1]}", file=sys.stderr)
sys.exit(1)
