#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Status bar (top) and nav bar (bottom) of the built-in screen, one process, started
and restarted by `phonectl bar run` (ADR 0017):

    bars.py [--notch-height N] [--inset N] [--flash-ms N]

Both are layer-shell surfaces in the *overlay* layer that reserve their height. sway
arranges that layer first, so the nav bar gets the very bottom edge and the on-screen
keyboard (top layer) opens above it; windows get the space in between and nothing draws
over the bars. Only the lock screen does (ext-session-lock is above every layer).

The status bar is as high as the camera notch (device.conf notch_height, 0 = none): the
clock left of the camera, Wi-Fi and battery right of it, and an orange dot before them
while a microphone is open (any capture device, looked at with every clock tick in ALSA's
own status files, so it also sees a recorder that goes around PipeWire; ADR 0026).
--inset keeps the text clear of rounded screen corners. State comes from `phonectl bar
status --json`; nav buttons run `phonectl <verb>`, flash on every press (--flash-ms), and
⊕ shows moving dots while the browser starts (phonectl keeps the file
$XDG_RUNTIME_DIR/lpl-browser-starting meanwhile). A tap on the status bar opens or closes the quick settings panel, which lives in this
process (quick.py; `phonectl quick` reaches it here); a tap on a nav button closes it.
While `phonectl power` has the screen off (its flag file) the status bar does nothing:
no clock ticks, no status calls; it catches up the moment the screen comes on.
"""
import argparse
import glob
import json
import os
import subprocess
import threading
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, Gio, GLib, Gtk, GtkLayerShell  # noqa: E402

from quick import Quick  # noqa: E402  (same folder)

NAV_HEIGHT = 36            # logical px
STATUS_EVERY = 10          # seconds between `phonectl bar status` calls
BROWSER_STARTING = f"/run/user/{os.getuid()}/lpl-browser-starting"   # phonectl
SCREEN_OFF = "{}/lpl-screen-off.{}".format(          # = phonectl screen_off_flag()
    os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"),
    os.path.basename(os.environ.get("SWAYSOCK", "none")))
BUSY_FRAMES = ("●··", "·●·", "··●")
# One per open capture stream of any sound card: "closed" while nobody records. PipeWire
# keeps a device open for a few seconds after the last stream (its suspend timeout).
CAPTURE_STATUS = "/proc/asound/card*/pcm*c/sub*/status"
BUTTONS = [
    ("prev", "◀", "win prev"),
    ("menu", "☰", "app menu"),
    ("home", "⌂", "app open shell --focus"),   # the shell window, not a new one
    ("browser", "⊕", "browser toggle"),  # 🌐 has no glyph in DejaVu
    ("kbd", "⌨", "kbd toggle"),
    ("next", "▶", "win next"),
]
CSS = b"""
window.lpl-bar { background-color: #101010; }
window.lpl-bar label { color: #e0e0e0; }
.lpl-nav button {
  background-color: #101010; background-image: none; border: none; border-radius: 0;
  box-shadow: none; text-shadow: none; outline-style: none; padding: 0;
  min-width: 0; min-height: 0;
}
.lpl-nav button:active { background-color: #404040; }
.lpl-nav button.flash { background-color: #e07000; }
.lpl-nav button.flash label { color: #101010; }
.lpl-nav label { font-family: monospace; font-size: 14pt; }
.lpl-nav button.busy label { color: #ff9500; }
.lpl-status label { font-family: monospace; font-size: 11pt; }
.lpl-status label.mic { color: #ff9500; }
window.lpl-status.flash { background-color: #e07000; }
window.lpl-status.flash label { color: #101010; }
"""


def output_of(cmd):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.strip() if r.returncode == 0 else None


def internal_monitor():
    """The Gdk monitor of the built-in output (matched by its position), or None."""
    name = output_of(["phonectl", "display", "internal"])
    raw = output_of(["swaymsg", "-r", "-t", "get_outputs"])
    rect = next((o["rect"] for o in json.loads(raw or "[]")
                 if o.get("name") == name and o.get("active")), None)
    display = Gdk.Display.get_default()
    for i in range(display.get_n_monitors()):
        g = display.get_monitor(i).get_geometry()
        if rect and (g.x, g.y) == (rect["x"], rect["y"]):
            return display.get_monitor(i)
    return None


def mic_open():
    """True while any sound card's capture device is open (a recording)."""
    for path in glob.glob(CAPTURE_STATUS):
        try:
            with open(path) as f:
                if f.readline().strip() != "closed":
                    return True
        except OSError:                            # the card just went away
            pass
    return False


def layer_window(name, edge, height, monitor):
    win = Gtk.Window()
    GtkLayerShell.init_for_window(win)
    GtkLayerShell.set_namespace(win, f"lpl-{name}")
    GtkLayerShell.set_layer(win, GtkLayerShell.Layer.OVERLAY)
    for e in (edge, GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
        GtkLayerShell.set_anchor(win, e, True)
    GtkLayerShell.set_exclusive_zone(win, height)
    if monitor:
        GtkLayerShell.set_monitor(win, monitor)    # phone-only UI (ADR 0005)
    win.set_size_request(-1, height)
    for cls in ("lpl-bar", f"lpl-{name}"):
        win.get_style_context().add_class(cls)
    return win


class NavBar:
    def __init__(self, flash_ms, monitor, quick):
        self.quick = quick
        self.win = layer_window("nav", GtkLayerShell.Edge.BOTTOM, NAV_HEIGHT, monitor)
        self.flash_ms, self.flashes, self.busy = flash_ms, {}, 0
        box = Gtk.Box(homogeneous=True)
        for name, glyph, verb in BUTTONS:
            button = Gtk.Button(label=glyph)
            button.set_name(name)
            button.set_can_focus(False)
            button.connect("pressed", self.flash)            # at touch down
            button.connect("clicked", self.clicked, verb)
            box.pack_start(button, True, True, 0)
            if name == "browser":
                self.browser, self.browser_glyph = button, glyph
        self.win.add(box)
        # busy indicator on ⊕: follow the marker file (inotify, no polling)
        self.marker = Gio.File.new_for_path(BROWSER_STARTING)
        self.monitor = self.marker.monitor_file(Gio.FileMonitorFlags.NONE, None)
        self.monitor.connect("changed", lambda *_: self.starting_changed())
        self.starting_changed()

    def clicked(self, _button, verb):
        self.quick.close()                       # a tap outside the panel closes it
        subprocess.Popen(["phonectl", *verb.split()], start_new_session=True)

    def flash(self, button):
        if button in self.flashes:
            GLib.source_remove(self.flashes[button])
        button.get_style_context().add_class("flash")
        self.flashes[button] = GLib.timeout_add(self.flash_ms, self.unflash, button)

    def unflash(self, button):
        button.get_style_context().remove_class("flash")
        del self.flashes[button]
        return False

    def starting_changed(self):
        if self.marker.query_exists(None) and not self.busy:
            self.frame = 0
            self.browser.get_style_context().add_class("busy")
            self.animate()
            self.busy = GLib.timeout_add(300, self.animate)
        elif not self.marker.query_exists(None) and self.busy:
            GLib.source_remove(self.busy)
            self.busy = 0
            self.browser.get_style_context().remove_class("busy")
            self.browser.set_label(self.browser_glyph)

    def animate(self):
        self.browser.set_label(BUSY_FRAMES[self.frame % len(BUSY_FRAMES)])
        self.frame += 1
        return True


class StatusBar:
    def __init__(self, height, inset, flash_ms, monitor, quick):
        self.quick = quick
        self.win = layer_window("status", GtkLayerShell.Edge.TOP, height, monitor)
        self.flash_ms, self.flashing = flash_ms, 0
        box = Gtk.Box(spacing=8)
        box.set_margin_start(inset)
        box.set_margin_end(inset)
        self.clock, self.wifi, self.battery = Gtk.Label(), Gtk.Label(), Gtk.Label()
        self.mic = Gtk.Label(label="●")
        self.mic.get_style_context().add_class("mic")
        self.mic.set_no_show_all(True)                  # shown only while recording
        box.pack_start(self.clock, False, False, 0)
        box.pack_end(self.battery, False, False, 0)
        box.pack_end(self.wifi, False, False, 0)
        box.pack_end(self.mic, False, False, 0)
        tap = Gtk.EventBox(visible_window=False)        # the whole bar is one button
        tap.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK)
        tap.connect("button-press-event", self.pressed)
        tap.connect("button-release-event", self.released)
        tap.add(box)
        self.win.add(tap)
        # screen on: awake set; kick: poll now (the screen just came on)
        self.awake, self.kick, self.ticking = threading.Event(), threading.Event(), 0
        self.screen_flag = Gio.File.new_for_path(SCREEN_OFF)
        self.screen_monitor = self.screen_flag.monitor_file(Gio.FileMonitorFlags.NONE, None)
        self.screen_monitor.connect("changed", lambda *_: self.screen_changed())
        self.screen_changed()
        threading.Thread(target=self.poll, daemon=True).start()

    def screen_changed(self):
        if self.screen_flag.query_exists(None):          # off: stop everything
            self.awake.clear()
            if self.ticking:
                GLib.source_remove(self.ticking)
                self.ticking = 0
        elif not self.ticking:                           # on: catch up at once
            self.tick()
            self.ticking = GLib.timeout_add_seconds(2, self.tick)
            self.awake.set()
            self.kick.set()

    def pressed(self, *_):
        if self.flashing:
            GLib.source_remove(self.flashing)
        self.win.get_style_context().add_class("flash")
        self.flashing = GLib.timeout_add(self.flash_ms, self.unflash)
        return True

    def unflash(self):
        self.win.get_style_context().remove_class("flash")
        self.flashing = 0
        return False

    def released(self, _widget, event):
        if event.button == 1:
            self.quick.toggle()
        return True

    def tick(self):
        time.tzset()                               # follow a changed time zone
        self.clock.set_text(time.strftime("%H:%M"))
        self.mic.set_visible(mic_open())
        return True

    def poll(self):
        while True:
            self.awake.wait()
            self.kick.clear()
            raw = output_of(["phonectl", "bar", "status", "--json"])
            if raw:
                GLib.idle_add(self.show, json.loads(raw))
            self.kick.wait(STATUS_EVERY)

    def show(self, state):
        wifi = state.get("wifi") or {}
        if not wifi.get("available"):
            self.wifi.set_text("")                 # no radio (the VM)
        elif wifi.get("state") == "connected":
            self.wifi.set_text("WiFi")
        else:                                      # on, but not connected: struck out
            self.wifi.set_markup('<span alpha="50%"><s>WiFi</s></span>')
        battery = state.get("battery") or {}
        percent = battery.get("percent")
        plus = "+" if battery.get("status") == "Charging" else ""
        self.battery.set_text("" if percent is None else f"{plus}{percent}%")
        return False


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--notch-height", type=int, default=0)
    parser.add_argument("--inset", type=int, default=0)
    parser.add_argument("--flash-ms", type=int, default=150)
    args = parser.parse_args()

    css = Gtk.CssProvider()
    css.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    monitor = internal_monitor()
    quick = Quick(monitor)
    bars = [NavBar(args.flash_ms, monitor, quick)]   # kept: their timers and monitor
    if args.notch_height > 0:
        bars.append(StatusBar(args.notch_height, args.inset, args.flash_ms, monitor, quick))
    for bar in bars:
        bar.win.show_all()
    # A display came or went: exit, `phonectl bar run` starts us again on the right one.
    for signal in ("monitor-added", "monitor-removed"):
        Gdk.Display.get_default().connect(signal, lambda *_: Gtk.main_quit())
    Gtk.main()


if __name__ == "__main__":
    main()
