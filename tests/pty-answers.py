#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run a command on a terminal of its own and type an answer at each prompt, in order
(for the smoke test: sudo and phonectl ask on the terminal).

    pty-answers.py PROMPT ANSWER [PROMPT ANSWER ...] -- COMMAND [ARG...]

An answer "@FILE" is that file's first line (a secret that mustn't be in arguments).

Exit status: the command's; 99 if it ended before every prompt appeared; 98 after 60 s.
Runs inside the VM; not shipped in the image.
"""
import os
import pty
import select
import sys
import time

split = sys.argv.index("--")
pairs = [(sys.argv[i].encode(), sys.argv[i + 1]) for i in range(1, split, 2)]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[split + 1], sys.argv[split + 1:])
seen, deadline = b"", time.monotonic() + 60
while time.monotonic() < deadline:
    if not select.select([fd], [], [], 1)[0]:
        continue
    try:
        data = os.read(fd, 4096)
    except OSError:                     # the command closed the terminal
        break
    if not data:
        break
    sys.stdout.buffer.write(data)
    sys.stdout.flush()
    seen += data
    if pairs and pairs[0][0] in seen:
        time.sleep(0.3)                 # let the program switch the echo off first
        seen = seen.split(pairs[0][0], 1)[1]
        answer = pairs.pop(0)[1]
        if answer.startswith("@"):
            with open(answer[1:]) as f:
                answer = f.readline().rstrip("\n")
        os.write(fd, (answer + "\n").encode())
else:
    os.kill(pid, 9)
    sys.exit(98)
status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
sys.exit(99 if pairs else status)
