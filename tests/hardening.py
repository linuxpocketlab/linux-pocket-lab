# SPDX-License-Identifier: GPL-3.0-or-later
# Run as phone on the device / VM (make test: python3 - < tests/hardening.py): the two
# sysctls of /etc/sysctl.d/90-lpl-hardening.conf (ADR 0022 note) do what they say.
# Prints one line per finding; exit 0 only if all hold.
import ctypes, errno, fcntl, os, pty, signal, subprocess, sys, termios, time

libc = ctypes.CDLL(None, use_errno=True)
libc.ptrace.argtypes = (ctypes.c_long, ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)
libc.ptrace.restype = ctypes.c_long
PTRACE_ATTACH, PTRACE_DETACH = 16, 17
bad = []


def attach(pid):
    """0 if attached (then detached again), else the errno."""
    if libc.ptrace(PTRACE_ATTACH, pid, None, None) == 0:
        os.waitpid(pid, 0)
        libc.ptrace(PTRACE_DETACH, pid, None, None)
        return 0
    return ctypes.get_errno()


for key, want in (("dev/tty/legacy_tiocsti", "0"), ("kernel/yama/ptrace_scope", "1")):
    with open(f"/proc/sys/{key}") as f:
        got = f.read().strip()
    print(f"{key.replace('/', '.')} = {got}")
    if got != want:
        bad.append(f"{key} is {got}, not {want}")

# TIOCSTI on our own terminal: refused (EIO) without CAP_SYS_ADMIN
_, slave = pty.openpty()
try:
    fcntl.ioctl(slave, termios.TIOCSTI, b"x")
    bad.append("TIOCSTI pushed a character into a terminal")
except OSError as e:
    print(f"TIOCSTI: refused ({errno.errorcode.get(e.errno, e.errno)})")
    if e.errno != errno.EIO:
        bad.append(f"TIOCSTI: {e}")

# a process of ours that isn't our descendant (sh exits, sleep goes to the reaper): refused
out = subprocess.run(["sh", "-c", "sleep 60 >/dev/null 2>&1 & echo $!"],
                     capture_output=True, text=True, check=True).stdout
other = int(out)
time.sleep(0.2)
err = attach(other)
os.kill(other, signal.SIGKILL)
print(f"ptrace attach to a non-descendant of the same user: {'allowed' if err == 0 else errno.errorcode.get(err, err)}")
if err != errno.EPERM:
    bad.append(f"ptrace of a non-descendant: {err or 'allowed'}")

# our own child: allowed (strace CMD, gdb ./prog)
child = subprocess.Popen(["sleep", "60"])
err = attach(child.pid)
child.kill(); child.wait()
print(f"ptrace attach to own child: {'allowed' if err == 0 else errno.errorcode.get(err, err)}")
if err != 0:
    bad.append(f"ptrace of own child refused ({errno.errorcode.get(err, err)})")

for b in bad:
    print("BAD", b)
sys.exit(1 if bad else 0)
