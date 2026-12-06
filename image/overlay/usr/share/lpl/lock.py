#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Linux Pocket Lab lock screen: a touch PIN pad on ext-session-lock (ADR 0012).

Started by `phonectl lock`, which waits for the line "locked" on stdout.
- Authentication via PAM only (service lpl-lock, python3-pampy): the PIN is the
  user's login password. Nothing is stored here.
- Fails closed: if this process dies, sway keeps the session locked. Recovery is
  `phonectl lock` again (over SSH): a new locker takes over and asks for the PIN.
- Rate limit: from the 3rd wrong attempt on, input is blocked for 5 s, doubling
  each time (max 5 min). The count comes from pam_faillock's tally (see
  /etc/pam.d/lpl-lock), so it survives a locker restart; a right PIN clears it.
- While the screen is off (`phonectl power`, flag file in $XDG_RUNTIME_DIR) all input
  is ignored and a half-typed PIN is dropped.
- The keypad is on the built-in output (--output-rect X,Y,W,H, logical pixels);
  other outputs get a blank surface. A hardware keyboard works on any of them
  (any characters, Backspace, Enter; Escape clears).
- First start of a release image (ADR 0022: /var/lib/lpl/first-start exists, `phone`
  has no password yet): instead of asking for the PIN it asks for a new one, twice, and
  sets it through `sudo -n /usr/share/lpl/first-start.py pin` (PIN on stdin; that
  helper works only while the marker exists). Then it unlocks; the admin password comes
  next, in the terminal (`phonectl setup`).
- After unlocking, the keyboard goes back to the window that had it (restore_focus).
- Shown with the screen on and no touch or key for device.conf lock_screen_timeout
  seconds (missing: 30, 0: never; the user layer may override; read each time), the
  screen goes off as with Power (`phonectl power blank`): then the phone may suspend.
  Not while choosing the first PIN.
"""
import argparse
import json
import os
import pwd
import struct
import subprocess
import sys
import threading
import time

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
gi.require_version("GtkSessionLock", "0.1")
gi.require_version("Pango", "1.0")
from gi.repository import Gdk, GLib, Gtk, GtkSessionLock, Pango  # noqa: E402

import pam  # noqa: E402  (Debian python3-pampy)

PAM_SERVICE = "lpl-lock"
FAILLOCK_DIR = "/var/lib/lpl/faillock"   # = dir= in /etc/pam.d/lpl-lock
FAIL_INTERVAL = 86400                     # = fail_interval= there
TALLY = struct.Struct("=52sHHQ")          # struct tally in Linux-PAM's faillock.h
TALLY_VALID = 0x1
FREE_ATTEMPTS = 3
FIRST_DELAY, MAX_DELAY = 5, 300   # seconds
FIRST_START = "/var/lib/lpl/first-start"    # = phonectl FIRST_START
FIRST_START_HELPER = "/usr/share/lpl/first-start.py"
PIN_MIN, PIN_MAX = 6, 12                    # = first-start.py
DEVICE_CONFS = ("/etc/lpl/device.conf",                   # = phonectl device_conf()
                os.path.expanduser("~/.config/lpl/device.conf"))
LOCK_SCREEN_TIMEOUT = 30                    # seconds; device.conf lock_screen_timeout
INPUT_EVENTS = {Gdk.EventType.BUTTON_PRESS, Gdk.EventType.TOUCH_BEGIN,
                Gdk.EventType.KEY_PRESS, Gdk.EventType.SCROLL}
SCREEN_OFF = "{}/lpl-screen-off.{}".format(          # = phonectl screen_off_flag()
    os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"),
    os.path.basename(os.environ.get("SWAYSOCK", "none")))

CSS = b"""
window { background: #101010; }
label { color: #e0e0e0; font-family: "DejaVu Sans"; }
#clock { font-size: 48px; }
#dots { font-size: 28px; min-height: 40px; }
#status { font-size: 16px; color: #d0a040; min-height: 24px; }
button {
  font-family: "DejaVu Sans"; font-size: 30px; color: #e0e0e0;
  background: #262626; background-image: none; border: none; box-shadow: none;
  border-radius: 14px; min-height: 76px; text-shadow: none;
}
button:active { background: #4a90d9; }
button:disabled label { color: #555555; }
"""


class Locker:
    def __init__(self, output_rect):
        self.user = pwd.getpwuid(os.getuid()).pw_name
        self.output_rect = output_rect
        self.pin = ""
        self.failures = 0
        self.blocked_until = 0.0              # wall clock (the tally stores time())
        self.checking = False
        self.buttons = []
        self.dots = self.status = self.clock = self.title = None
        # first start: no PIN yet, choose one (ADR 0022). new_pin: the first entry.
        self.setup = os.path.exists(FIRST_START)
        self.new_pin = None
        self.setup_error = ""
        self.last_input = time.monotonic()   # for lock_screen_timeout
        self.lock = GtkSessionLock.prepare_lock()
        self.lock.connect("locked", self.on_locked)
        self.lock.connect("finished", self.on_finished)
        self.is_locked = False
        self.load_failures()

    # ---- lock lifecycle ----

    def start(self):
        style = Gtk.CssProvider()
        style.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), style, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        display = Gdk.Display.get_default()
        Gdk.event_handler_set(self.on_event)  # every touch or key, whichever widget gets it
        self.lock.lock_lock()
        monitors = [display.get_monitor(i) for i in range(display.get_n_monitors())]
        pad = self.pad_monitor(monitors)
        for m in monitors:
            self.add_surface(m, keypad=(m == pad))
        # A display plugged in while locked gets a blank surface.
        display.connect("monitor-added", lambda _d, m: self.add_surface(m, keypad=False))

    def pad_monitor(self, monitors):
        """The built-in output (matched by logical position/size), else the first one."""
        for m in monitors:
            g = m.get_geometry()
            if self.output_rect and (g.x, g.y, g.width, g.height) == self.output_rect:
                return m
        for m in monitors:
            g = m.get_geometry()
            if self.output_rect and (g.x, g.y) == self.output_rect[:2]:
                return m
        return monitors[0] if monitors else None

    def add_surface(self, monitor, keypad):
        window = Gtk.Window()
        window.connect("key-press-event", self.on_key)
        if keypad:
            window.add(self.build_keypad())
        self.lock.new_surface(window, monitor)
        window.show_all()

    def on_locked(self, _lock):
        self.is_locked = True
        print("locked", flush=True)          # phonectl lock waits for this line
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, 1)                  # don't keep the caller's pipe open

    def on_finished(self, _lock):
        # The compositor refused the lock, or another locker replaced this one.
        if not self.is_locked:
            print("failed", flush=True)
        Gtk.main_quit()

    def unlock(self):
        self.lock.unlock_and_destroy()
        Gdk.Display.get_default().sync()       # sway has handled the unlock
        restore_focus()
        Gtk.main_quit()

    # ---- UI ----

    def build_keypad(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8,
                      margin_start=24, margin_end=24, margin_top=48, margin_bottom=32)
        self.clock = Gtk.Label(name="clock")
        # Ellipsized: a label wider than the lock surface made GTK draw a bigger buffer
        # than sway configured, a protocol error that killed the PIN pad (12 digits at
        # 432 logical px, 2026-12-03).
        self.dots = Gtk.Label(name="dots", ellipsize=Pango.EllipsizeMode.START)
        self.status = Gtk.Label(name="status")
        self.title = Gtk.Label(label="Enter PIN")
        for w in (self.clock, self.title, self.dots, self.status):
            box.pack_start(w, False, False, 0)
        box.pack_start(Gtk.Box(), True, True, 0)             # push the keys down
        grid = Gtk.Grid(row_spacing=12, column_spacing=12,
                        row_homogeneous=True, column_homogeneous=True)
        keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "OK"]
        for i, key in enumerate(keys):
            b = Gtk.Button(label=key)
            b.connect("clicked", lambda _b, k=key: self.press(k))
            grid.attach(b, i % 3, i // 3, 1, 1)
            self.buttons.append(b)
        box.pack_start(grid, False, False, 0)
        self.tick()
        GLib.timeout_add_seconds(1, self.tick)
        return box

    def tick(self):
        if self.clock:
            self.clock.set_text(time.strftime("%H:%M"))
        self.refresh()
        self.idle_check()
        return True

    def on_event(self, event):
        if event.type in INPUT_EVENTS:
            self.last_input = time.monotonic()
        Gtk.main_do_event(event)

    def idle_check(self):
        """No input for lock_screen_timeout s with the screen on: off, as Power does. The
        time counts from the last touch or key, or from the screen coming on (monotonic:
        not while suspended)."""
        now = time.monotonic()
        if os.path.exists(SCREEN_OFF) or self.setup or self.checking:
            self.last_input = now
            return
        timeout = lock_screen_timeout()
        if timeout and now - self.last_input >= timeout:
            self.last_input = now
            print(f"lock.py: no input for {timeout} s: screen off", file=sys.stderr, flush=True)
            threading.Thread(target=subprocess.run, daemon=True,
                             args=(["phonectl", "power", "blank"],),
                             kwargs={"stdin": subprocess.DEVNULL,
                                     "stdout": subprocess.DEVNULL}).start()

    def refresh(self):
        if os.path.exists(SCREEN_OFF):
            self.pin = ""
        wait = 0 if self.setup else int(self.blocked_until - time.time() + 0.999)
        enabled = not self.checking and wait <= 0
        for b in self.buttons:
            b.set_sensitive(enabled)
        if self.dots:
            self.dots.set_text(" ".join("●" * len(self.pin)))
        if self.title and self.setup:
            self.title.set_text(f"Choose a PIN ({PIN_MIN} to {PIN_MAX} digits)"
                                if self.new_pin is None else "Enter the new PIN again")
        if self.status and self.setup:
            self.status.set_text("Setting the PIN…" if self.checking else self.setup_error)
        elif self.status:
            if self.checking:
                self.status.set_text("Checking…")
            elif wait > 0:
                self.status.set_text(f"Wrong PIN. Try again in {wait} s")
            elif self.failures:
                self.status.set_text("Wrong PIN")
            else:
                self.status.set_text("")

    # ---- input ----

    def input_allowed(self):
        return not self.checking and (self.setup or time.time() >= self.blocked_until)

    def press(self, key):
        if os.path.exists(SCREEN_OFF) or not self.input_allowed():
            return
        if key == "⌫":
            self.pin = self.pin[:-1]
        elif key == "OK":
            self.submit()
        elif key == "clear":
            self.pin = ""
        elif len(self.pin) < 128:
            self.pin += key
        self.refresh()

    def on_key(self, _window, event):
        name = Gdk.keyval_name(event.keyval)
        if name in ("Return", "KP_Enter"):
            self.press("OK")
        elif name == "BackSpace":
            self.press("⌫")
        elif name == "Escape":
            self.press("clear")
        else:
            char = chr(Gdk.keyval_to_unicode(event.keyval) or 0)
            if char.isprintable() and char:
                self.press(char)
        return True

    # ---- authentication (PAM, off the UI thread) ----

    def submit(self):
        if not self.pin:
            return
        if self.setup:
            return self.submit_new_pin()
        secret, self.pin = self.pin, ""
        self.checking = True
        threading.Thread(target=self.check, args=(secret,), daemon=True).start()

    def check(self, secret):
        try:
            ok = pam.authenticate(self.user, secret, service=PAM_SERVICE)
        except Exception as e:                # any PAM error counts as a failure
            print(f"lock.py: PAM error: {e}", file=sys.stderr)
            ok = False
        GLib.idle_add(self.checked, ok)

    def checked(self, ok):
        self.checking = False
        if ok:
            self.unlock()
            return False
        self.load_failures()
        print(f"lock.py: wrong PIN ({self.failures})", file=sys.stderr)
        self.refresh()
        return False

    # ---- first start: choose a PIN (ADR 0022) ----

    def submit_new_pin(self):
        pin, self.pin = self.pin, ""
        if self.new_pin is None:
            if not (pin.isascii() and pin.isdigit() and PIN_MIN <= len(pin) <= PIN_MAX):
                self.setup_error = f"Digits only, {PIN_MIN} to {PIN_MAX} of them"
            else:
                self.new_pin, self.setup_error = pin, ""
            return
        first, self.new_pin = self.new_pin, None
        if pin != first:
            self.setup_error = "The PINs were not the same. Again, please"
            return
        self.checking = True
        threading.Thread(target=self.set_pin, args=(pin,), daemon=True).start()

    def set_pin(self, pin):
        try:
            r = subprocess.run(["sudo", "-n", FIRST_START_HELPER, "pin"], input=pin + "\n",
                               capture_output=True, text=True, timeout=60)
            ok, why = r.returncode == 0, r.stderr.strip()
        except (OSError, subprocess.TimeoutExpired) as e:
            ok, why = False, str(e)
        GLib.idle_add(self.pin_set, ok, why)

    def pin_set(self, ok, why):
        self.checking = False
        if ok:
            print("lock.py: first start: new PIN set", file=sys.stderr)
            self.unlock()
            return False
        print(f"lock.py: first start: setting the PIN failed: {why}", file=sys.stderr)
        if not os.path.exists(FIRST_START):        # done meanwhile (e.g. over SSH)
            self.setup, self.setup_error = False, ""
            self.title.set_text("Enter PIN")
        else:
            self.setup_error = "Could not set the PIN. Try again"
        self.refresh()
        return False

    def load_failures(self):
        """Failed attempts from pam_faillock's tally -> failures, blocked_until."""
        try:
            with open(os.path.join(FAILLOCK_DIR, self.user), "rb") as f:
                data = f.read()
        except FileNotFoundError:
            data = b""
        except OSError as e:                  # unreadable: block as after many failures
            print(f"lock.py: faillock tally: {e}", file=sys.stderr)
            self.failures, self.blocked_until = 99, time.time() + MAX_DELAY
            return
        now = time.time()
        times = [t for _src, _res, status, t in
                 (TALLY.unpack_from(data, o) for o in range(0, len(data) - TALLY.size + 1, TALLY.size))
                 if status & TALLY_VALID and t > now - FAIL_INTERVAL]
        self.failures = len(times)
        self.blocked_until = 0.0
        if self.failures >= FREE_ATTEMPTS:
            delay = min(FIRST_DELAY * 2 ** (self.failures - FREE_ATTEMPTS), MAX_DELAY)
            self.blocked_until = max(times) + delay


def lock_screen_timeout():
    """device.conf lock_screen_timeout, the user layer's if it has one (missing or not a
    number: LOCK_SCREEN_TIMEOUT; 0: never)."""
    value = None
    for path in DEVICE_CONFS:
        try:
            with open(path, errors="replace") as f:
                for line in f:
                    key, sep, v = line.partition("=")
                    if sep and key.strip() == "lock_screen_timeout" and v.strip():
                        value = v.strip()
        except OSError:                      # a broken user file must never stop the lock
            pass
    try:
        return max(0, int(value)) if value is not None else LOCK_SCREEN_TIMEOUT
    except ValueError:
        return LOCK_SCREEN_TIMEOUT


def restore_focus():
    """A tap or click on the PIN pad leaves sway's keyboard focus on the workspace after
    the unlock, not on its window (sway 1.10; seen on the phone and with a click in the
    VM; the keyboard alone keeps it): the terminal then needs a tap first. Give it back
    to the window of that workspace that had it last."""
    def swaymsg(*args):
        return subprocess.run(["swaymsg", *args], capture_output=True, text=True,
                              timeout=5).stdout
    try:
        stack = [json.loads(swaymsg("-r", "-t", "get_tree"))]
        while stack:
            node = stack.pop()
            if node.get("focused"):
                if node.get("type") == "workspace" and (node.get("nodes")
                                                        or node.get("floating_nodes")):
                    swaymsg("focus", "child")
                return
            stack += node.get("nodes", []) + node.get("floating_nodes", [])
    except (OSError, ValueError, subprocess.TimeoutExpired) as e:
        print(f"lock.py: focus after unlock: {e}", file=sys.stderr)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--output-rect", help="built-in output X,Y,W,H (logical px)")
    args = ap.parse_args()
    rect = tuple(int(v) for v in args.output_rect.split(",")) if args.output_rect else None
    if not GtkSessionLock.is_supported():
        print("failed", flush=True)
        sys.exit("lock.py: compositor has no ext-session-lock-v1")
    Locker(rect).start()
    Gtk.main()


if __name__ == "__main__":
    main()
