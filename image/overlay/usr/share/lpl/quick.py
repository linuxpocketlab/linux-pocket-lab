#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Quick settings panel (docs/specs/quick-settings.md): a touch front end for phonectl
verbs, on the built-in screen between the status bar and the nav bar.

Part of the bars process (bars.py imports it), so that it opens and closes at once: a
process of its own took most of a second on the phone to load GTK (owner, 2026-11-30).
A tap on the status bar calls it directly; `phonectl quick show|hide|status` reach it
over a socket in $XDG_RUNTIME_DIR. It opens with the last known state and reads the
current one (`phonectl quick state`) right after; while open, the info line follows
`phonectl status --json` every 2 s. Closed by a tap below the panel, a swipe up, a tap
on a bar, Lock / Suspend / Restart / Power off / the keyboard tile, and every lock.
"""
import json
import os
import socket
import subprocess
import threading
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GLib, Gtk, GtkLayerShell  # noqa: E402

SOCKET = f"/run/user/{os.getuid()}/lpl-quick.sock"        # phonectl QUICK_SOCKET
REFRESH_EVERY = 2          # seconds between info line updates
SLIDER_EVERY = 0.1         # seconds: at most 10 calls a second per slider
SWIPE_UP = 60              # logical px
TILES_PER_ROW = 4          # five ("Bluetooth" the widest) were wider than the phone (432 px)
CSS = b"""
window.lpl-quick { background-color: rgba(0, 0, 0, 0.6); }
.panel { background-color: #101010; border-bottom: 1px solid #404040; }
.panel label { color: #e0e0e0; font-family: monospace; font-size: 11pt; }
.panel label.icon { font-size: 18pt; }
.panel button {
  background-color: #262626; background-image: none; border: none; border-radius: 8px;
  box-shadow: none; text-shadow: none; outline-style: none; padding: 0 2px;
  min-width: 48px; min-height: 52px;
}
.panel button.on, .panel button:active { background-color: #e07000; }
.panel button.on label, .panel button:active label { color: #101010; }
.panel button.on:active { background-color: #a05000; }
.panel scale { min-height: 52px; padding: 0 14px; }
.panel scale trough {
  min-height: 8px; background-color: #404040; background-image: none; border: none;
  border-radius: 4px;
}
.panel scale highlight {
  min-height: 8px; background-color: #e07000; background-image: none; border: none;
  border-radius: 4px;
}
.panel scale slider {
  min-width: 28px; min-height: 28px; margin: -10px; border-radius: 14px; border: none;
  background-color: #e0e0e0; background-image: none; box-shadow: none;
}
.panel scale slider:active { background-color: #e07000; }
"""


def read(*args):
    """The output of `phonectl ARGS`, None if it failed."""
    try:
        r = subprocess.run(["phonectl", *args], capture_output=True, text=True, timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.strip() if r.returncode == 0 else None


def phonectl(*args, done):
    """Run `phonectl ARGS` beside the UI; done(its output, None if it failed) on the UI
    thread."""
    def work():
        GLib.idle_add(done, read(*args))      # done returns None: called once
    threading.Thread(target=work, daemon=True).start()


def launch(*args):
    """Start `phonectl ARGS` on its own: it goes on when the panel closes."""
    return subprocess.Popen(["phonectl", *args], start_new_session=True,
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL)


def button(label, clicked, name=None):
    b = Gtk.Button(label=label)
    b.set_can_focus(False)
    if name:
        b.set_name(name)
    b.connect("clicked", lambda _b: clicked())
    return b


def set_class(widget, name, present):
    context = widget.get_style_context()
    (context.add_class if present else context.remove_class)(name)


class Slider:
    """A level verb (brightness, volume): icon, full-width slider, percent. Changes are
    applied while sliding, one call at a time and the newest value last."""

    def __init__(self, verb, icon, state):
        self.verb, self.pending, self.busy, self.updating = verb, None, False, False
        self.touched = self.closed = False      # touched: a later state read doesn't count
        self.muted = state.get("muted", False)
        self.row = Gtk.Box(spacing=4)
        self.icon = Gtk.Label()
        self.icon.get_style_context().add_class("icon")
        if state.get("mutable"):                      # the icon is the mute button
            widget = Gtk.Button()
            widget.set_can_focus(False)
            widget.set_name(f"{verb}-mute")
            widget.add(self.icon)
            widget.connect("clicked", lambda _b: self.toggle_mute())
        else:
            widget = self.icon
        widget.set_size_request(52, -1)               # sliders line up
        self.glyph = icon
        self.scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL,
                                              state.get("min", 0), 100, 1)
        self.scale.set_name(verb)
        self.scale.set_draw_value(False)
        self.scale.set_can_focus(False)
        self.value = Gtk.Label(xalign=1)
        self.value.set_width_chars(5)
        self.row.pack_start(widget, False, False, 0)
        self.row.pack_start(self.scale, True, True, 0)
        self.row.pack_start(self.value, False, False, 0)
        self.scale.connect("value-changed", self.changed)
        self.show(state)

    def label(self):
        percent = int(round(self.scale.get_value()))
        self.value.set_text("muted" if self.muted else f"{percent} %")
        self.icon.set_markup(f"<s>{self.glyph}</s>" if self.muted else self.glyph)

    def show(self, state):
        self.updating = True
        self.muted = state.get("muted", False)
        self.scale.set_value(state["percent"])
        self.updating = False
        self.label()

    def toggle_mute(self):
        self.touched = True

        def done(out):
            if out and not self.closed:
                self.show(json.loads(out))
        phonectl(self.verb, "unmute" if self.muted else "mute", "--json", done=done)

    def changed(self, _scale):
        if self.updating:
            return
        self.touched = True
        if self.muted:                                 # sliding means: let me hear it
            self.muted = False
            launch(self.verb, "unmute")
        self.label()
        self.pending = int(round(self.scale.get_value()))
        self.send()

    def send(self):
        if self.busy or self.pending is None:
            return
        value, self.pending, self.busy = self.pending, None, True
        started = time.monotonic()

        def done(_out):
            wait = max(0.0, SLIDER_EVERY - (time.monotonic() - started))
            GLib.timeout_add(int(wait * 1000), self.free)
        phonectl(self.verb, "set", str(value), done=done)

    def free(self):
        self.busy = False
        if not self.closed:
            self.send()
        return False

    def close(self):
        """A value still waiting is set all the same."""
        self.closed = True
        if self.pending is not None:
            launch(self.verb, "set", str(self.pending))


class Switch:
    """An on/off tile (wifi, bt, sleep): accent colour when on, a tap switches. key: what
    says "on" in `phonectl VERB status --json`."""

    def __init__(self, verb, label, state, key="powered"):
        self.verb, self.key, self.busy, self.touched, self.closed = verb, key, False, False, False
        self.button = button(label, self.toggle, name=verb)
        self.show(state)

    def show(self, state):
        self.on = bool(state.get(self.key))
        set_class(self.button, "on", self.on)

    def toggle(self):
        if self.busy:
            return
        self.busy = self.touched = True
        set_class(self.button, "on", not self.on)      # at once; then what is really so

        def switched(_out):
            phonectl(self.verb, "status", "--json", done=checked)

        def checked(out):
            self.busy = False
            if not self.closed:
                self.show(json.loads(out) if out else {self.key: self.on})
        phonectl(self.verb, "off" if self.on else "on", done=switched)


class DataSwitch:
    """The mobile data tile: accent colour when on; under the name "off", "connecting",
    "on", or why it is off (`phonectl data status`: no SIM, roaming, dropped, ...). A tap
    switches; a tap while connecting stops it."""

    def __init__(self, state):
        self.asked, self.process = None, None       # "on" / "off" while that verb runs
        self.closed = self.reading = False
        self.button = button("Data", self.toggle, name="data")
        self.show(state)

    def show(self, state):
        self.state = state
        on = bool(state.get("on")) and self.asked != "off"
        if self.asked == "off":
            text = "off"
        elif on:
            text = "on"
        elif self.asked == "on" or state.get("connecting"):
            text = "connecting"
        else:
            why = state.get("why")
            text = "off" if why in (None, "switched off") else why    # = phonectl
        label = self.button.get_child()
        label.set_justify(Gtk.Justification.CENTER)
        label.set_markup(f'Data\n<span size="small">{GLib.markup_escape_text(text)}</span>')
        set_class(self.button, "on", on)

    def toggle(self):
        if self.asked == "off":
            return
        if self.state.get("on") or self.state.get("connecting"):
            self.ask("off")
        elif self.asked is None:                    # not twice while it starts
            self.ask("on")

    def ask(self, what):
        """Run `phonectl data on | off`, on its own: a connect takes a while, and goes on
        when the panel closes."""
        process = self.process = launch("data", what)
        self.asked = what
        self.show(self.state)

        def wait():
            process.wait()
            out = read("data", "status", "--json")
            GLib.idle_add(done, out)

        def done(out):
            if self.process is process and not self.closed:
                self.asked = None
                self.show(json.loads(out) if out else self.state)
        threading.Thread(target=wait, daemon=True).start()

    def refresh(self):
        def done(out):
            self.reading = False
            if out and not self.closed:
                self.show(json.loads(out))
        if not self.reading:
            self.reading = True
            phonectl("data", "status", "--json", done=done)


def layout(state):
    """What the panel is built from: another one means another panel."""
    parts = [name for name in ("brightness", "volume", *state.get("tiles", []))
             if (state.get(name) or {}).get("available") or name == "kbd"]
    return parts, bool((state.get("volume") or {}).get("mutable"))


class Panel:
    def __init__(self, state, monitor, on_close):
        self.state, self.layout, self.on_close = state, layout(state), on_close
        self.sliders, self.switches, self.refreshing, self.closed = [], {}, False, False
        self.data = None                                # the mobile data tile
        self.win = Gtk.Window()
        self.win.get_style_context().add_class("lpl-quick")
        visual = self.win.get_screen().get_rgba_visual()
        if visual:
            self.win.set_visual(visual)                # the dimmed screen below the panel
        GtkLayerShell.init_for_window(self.win)
        GtkLayerShell.set_namespace(self.win, "lpl-quick")
        GtkLayerShell.set_layer(self.win, GtkLayerShell.Layer.OVERLAY)
        # all edges, no exclusive zone: the space the bars (and the keyboard) leave
        for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM,
                     GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
            GtkLayerShell.set_anchor(self.win, edge, True)
        GtkLayerShell.set_monitor(self.win, monitor)       # phone-only UI (ADR 0005)

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        panel = Gtk.EventBox()
        panel.get_style_context().add_class("panel")
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, margin=12)
        panel.add(box)
        outer.pack_start(panel, False, False, 0)
        dim = Gtk.EventBox(visible_window=False)       # a tap below the panel closes it
        dim.add_events(Gdk.EventMask.BUTTON_RELEASE_MASK)
        dim.connect("button-release-event", lambda *_: self.close() or True)
        outer.pack_start(dim, True, True, 0)
        self.win.add(outer)

        info = Gtk.Box(spacing=16)
        self.battery, self.network, self.clock = Gtk.Label(), Gtk.Label(), Gtk.Label()
        self.network.set_ellipsize(3)                  # Pango.EllipsizeMode.END
        self.network.set_xalign(1)
        info.pack_start(self.battery, False, False, 0)
        info.pack_end(self.clock, False, False, 0)
        info.pack_end(self.network, True, True, 0)
        box.pack_start(info, False, False, 0)

        for verb, icon in (("brightness", "☀"), ("volume", "♪")):
            if (state.get(verb) or {}).get("available"):
                slider = Slider(verb, icon, state[verb])
                self.sliders.append(slider)
                box.pack_start(slider.row, False, False, 0)

        shown = []
        for name in state.get("tiles", []):
            available = (state.get(name) or {}).get("available")
            if name in ("wifi", "bt") and available:
                label = "Wi-Fi" if name == "wifi" else "Bluetooth"
                self.switches[name] = Switch(name, label, state[name])
                shown.append(self.switches[name].button)
            elif name == "sleep" and available:        # suspend when locked (ADR 0018)
                self.switches[name] = Switch(name, "Sleep", state[name], key="on")
                shown.append(self.switches[name].button)
            elif name == "data" and available:
                self.data = DataSwitch(state[name])
                shown.append(self.data.button)
            elif name == "kbd":                        # then close: the keys are wanted
                key = button("⌨", lambda: self.run("kbd", "toggle"), "kbd")
                key.get_child().get_style_context().add_class("icon")
                shown.append(key)
        if shown:                                      # rows of TILES_PER_ROW, equal widths
            tiles = Gtk.Grid(row_spacing=8, column_spacing=8, column_homogeneous=True)
            for i, tile in enumerate(shown):
                tile.set_hexpand(True)
                tiles.attach(tile, i % TILES_PER_ROW, i // TILES_PER_ROW, 1, 1)
            box.pack_start(tiles, False, False, 0)

        self.actions = Gtk.Stack()
        for page, entries in (
                ("main", (("Lock", lambda: self.run("lock"), "lock"),
                          ("Suspend", lambda: self.run("suspend"), "suspend"),
                          ("Power…", lambda: self.page("power"), "power"))),
                ("power", (("Restart", lambda: self.run("power", "restart"), "restart"),
                           ("Power off", lambda: self.run("power", "off"), "off"),
                           ("Cancel", lambda: self.page("main"), "cancel")))):
            row = Gtk.Box(spacing=8, homogeneous=True)
            for label, clicked, name in entries:
                row.pack_start(button(label, clicked, name), True, True, 0)
            row.show_all()
            self.actions.add_named(row, page)
        box.pack_start(Gtk.Separator(), False, False, 0)
        box.pack_start(self.actions, False, False, 0)

        self.start = None                              # where a touch began (swipe)
        self.show_info(state)
        self.timer = GLib.timeout_add_seconds(REFRESH_EVERY, self.refresh)
        self.win.show_all()

    def update(self, state):
        """A fresh state of the same layout; what the user has touched stays."""
        self.state = state
        for slider in self.sliders:
            if not slider.touched:
                slider.show(state[slider.verb])
        for name, switch in self.switches.items():
            if not switch.touched:
                switch.show(state[name])
        if self.data and self.data.asked is None:
            self.data.show(state["data"])
        self.show_info(state)

    def last_state(self):
        """The state as left on the panel: what the next one opens with."""
        state = dict(self.state)
        for slider in self.sliders:
            state[slider.verb] = state[slider.verb] | {
                "percent": int(round(slider.scale.get_value())), "muted": slider.muted}
        for name, switch in self.switches.items():
            state[name] = state[name] | {switch.key: switch.on}
        if self.data:
            state["data"] = state["data"] | self.data.state
        return state

    def page(self, name):
        self.actions.set_visible_child_name(name)

    def swipe(self, event):
        """Swipe up closes, wherever it starts. Sees each event before GTK does (a
        button claims its touch, so a gesture on the window would never see it)."""
        window = event.get_window()
        if not window or window.get_toplevel() != self.win.get_window():
            return
        kind = event.type
        if kind in (Gdk.EventType.BUTTON_PRESS, Gdk.EventType.TOUCH_BEGIN):
            self.start = event.get_root_coords()[1:]
        elif self.start and kind in (Gdk.EventType.MOTION_NOTIFY, Gdk.EventType.TOUCH_UPDATE,
                                     Gdk.EventType.BUTTON_RELEASE, Gdk.EventType.TOUCH_END):
            x, y = (now - then for now, then in zip(event.get_root_coords()[1:], self.start))
            if y < -SWIPE_UP and -y > 2 * abs(x):      # sideways is a slider's
                self.start = None
                GLib.idle_add(self.close)              # after GTK has had the event

    def run(self, *args):
        """An action that ends the panel: close, then do it."""
        self.close()
        launch(*args)

    def show_info(self, state):
        time.tzset()                                   # follow a changed time zone
        self.clock.set_text(time.strftime("%H:%M"))
        battery = state.get("battery") or {}
        percent, status = battery.get("percent"), battery.get("status")
        extra = {"Charging": " ▲ charging", "Full": " full"}.get(status, "")
        self.battery.set_text("" if percent is None else f"{percent} %{extra}")
        wifi = state.get("wifi") or {}
        if not wifi.get("available"):
            self.network.set_text("")
        elif not wifi.get("powered"):
            self.network.set_text("Wi-Fi off")
        else:
            self.network.set_text(wifi.get("ssid") or "no network")
        tile = self.switches.get("wifi")
        if tile and wifi.get("available") and not tile.busy:
            tile.show(wifi)

    def refresh(self):
        def done(out):
            self.refreshing = False
            if out and not self.closed:
                self.show_info(json.loads(out))
        if not self.refreshing:                        # a slow answer: no pile-up
            self.refreshing = True
            phonectl("status", "--json", done=done)
        if self.data:
            self.data.refresh()
        return True

    def close(self):
        if not self.closed:
            self.closed = True
            GLib.source_remove(self.timer)
            if self.data:
                self.data.closed = True
            for part in (*self.sliders, *self.switches.values()):
                if isinstance(part, Slider):
                    part.close()
                else:
                    part.closed = True
            self.on_close(self)                        # while the widgets can be read
            self.win.destroy()
        return False                                   # also a GLib callback


class Quick:
    """The panel's place in the bars process: opens and closes it, keeps the last state,
    answers phonectl on SOCKET."""

    def __init__(self, monitor):
        self.monitor = monitor                         # the built-in one, or None
        self.panel, self.state, self.reading = None, None, False
        css = Gtk.CssProvider()
        css.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        Gdk.event_handler_set(self.event)
        try:
            os.unlink(SOCKET)                          # left by the bars before these
        except FileNotFoundError:
            pass
        self.server = socket.socket(socket.AF_UNIX)
        self.server.bind(SOCKET)
        self.server.listen()
        GLib.io_add_watch(self.server.fileno(), GLib.PRIORITY_DEFAULT, GLib.IOCondition.IN,
                          self.request)
        self.read()

    def event(self, event, *_):
        try:                                           # whatever happens, GTK gets it
            if self.panel:
                self.panel.swipe(event)
        finally:
            Gtk.main_do_event(event)

    def read(self):
        """Fetch the current state: for the open panel, and for the next one."""
        def done(out):
            self.reading = False
            if not out:
                return
            self.state = json.loads(out)
            if self.panel and layout(self.state) == self.panel.layout:
                self.panel.update(self.state)
            elif self.panel:                           # e.g. the sound card appeared
                old, self.panel = self.panel, None
                old.on_close = lambda _panel: None
                old.close()
                self.panel = Panel(self.state, self.monitor, self.closed)
        if not self.reading:
            self.reading = True
            phonectl("quick", "state", done=done)
        return False

    def open(self):
        if self.panel:
            return
        if not self.monitor:                           # never on another display
            raise RuntimeError("the built-in screen is off or disabled")
        if self.state is None:                         # the first reading isn't in yet
            out = read("quick", "state")
            if not out:
                raise RuntimeError("`phonectl quick state` failed")
            self.state = json.loads(out)
        self.panel = Panel(self.state, self.monitor, self.closed)
        self.read()

    def close(self):
        if self.panel:
            self.panel.close()

    def closed(self, panel):
        self.panel, self.state = None, panel.last_state()
        GLib.timeout_add(1000, self.read)              # once its last changes are made

    def toggle(self):
        try:
            self.close() if self.panel else self.open()
        except RuntimeError as e:
            print(f"quick settings: {e}", flush=True)

    def request(self, *_):
        """One command per connection (show, hide, status); the answer ("open", "closed"
        or "error: ...") goes out once the screen shows it."""
        connection = self.server.accept()[0]
        connection.settimeout(1)
        error = None
        try:
            command = connection.recv(32).decode(errors="replace").strip()
            if command == "show":
                self.open()
            elif command == "hide":
                self.close()
            elif command != "status":
                error = f"unknown command '{command}'"
        except (OSError, RuntimeError, ValueError) as e:
            error = str(e)
        GLib.idle_add(self.answer, connection, error, priority=GLib.PRIORITY_LOW)
        return True

    def answer(self, connection, error):
        Gdk.Display.get_default().sync()
        reply = f"error: {error}" if error else "open" if self.panel else "closed"
        try:
            with connection:
                connection.sendall(reply.encode())
        except OSError:
            pass                                       # the caller has gone
        return False
