# Proposal: `sandbox` — lightweight isolation for third-party apps

Status: **proposed**; v1 (`tui-net` profile, the manifest field, D-Bus notifications
proxy, tmux `allow-passthrough off`) together with the first messenger, after launch;
GUI part, seccomp and per-app firewall later (planning chat, owner, 2026-12-06; TASKS
"After launch"). Nothing implemented, nothing installed.
Source: the on-phone agent's proposal of 2026-12-04 (ADR 0020 proposals), unchanged
below this header.
Date: 2026-12-04. Device checked: OnePlus 6 (enchilada, SDM845), kernel 6.18-sdm845,
sway 1.10.1, systemd 257.

## Problem

Every app from `apps/*.toml` runs as `phone` with everything `phone` has. A third-party
app (a TUI tool from pip/cargo/a git clone, a GUI app) can today:

| Reaches | Consequence |
|---|---|
| `$XDG_RUNTIME_DIR/sway-ipc.*.sock` | `swaymsg exec …`: run anything, outside any sandbox |
| tmux socket `/tmp/tmux-1000/default` | `send-keys` into the user's shell; read all panes |
| TIOCSTI on its controlling tty | inject keystrokes into the pane it runs in |
| Wayland socket (unfiltered) | wlr-screencopy (watch the PIN being typed), virtual-keyboard (type into the terminal), layer-shell (draw a fake lock screen), data-control (read the clipboard) |
| `~/.local/share/lpl/sms/` | one-time login codes |
| `phonectl` | mobile data on, Wi-Fi connect, VNC, SMS read/delete |
| `~/.config/lpl/hooks`, `bin/`, `~/.local/bin`, `~/.bashrc`, `~/.config/systemd/user` | persistence |
| `~/.ssh`, `$SSH_AUTH_SOCK`, `~/.claude`, `~/.mozilla`, `~/.config/lpl` git history | credentials, private data |
| session D-Bus | notifications spoofing, anything else on the bus |
| the network | exfiltration of all of the above |

There is no way to say "run this app, but only let it see its own files".

## Goals and non-goals

Goals
- One opt-in manifest field: `sandbox = "PROFILE"`; apps without it behave as today.
- No setuid binaries, no daemon, no container images; small RAM/storage cost.
- Closes the full-escape paths above (sway IPC, tmux, TIOCSTI, privileged Wayland
  protocols) for sandboxed apps.
- Per-app resource limits and a clean "kill everything of this app".
- Works through `phonectl app open`, the launcher and key bindings unchanged.

Non-goals
- Protection against kernel exploits (shared kernel; this is not a VM).
- Sandboxing the system apps (shell, edit, files, browser).
- Sandboxing apps the user runs by hand in a shell (they can call `lpl-sandbox` directly).
- Per-app firewall rules in the first step (see "Later").

## Environment found on the phone

- Unprivileged user namespaces work (`unshare -Urn true` succeeds,
  `user.max_user_namespaces` = 30570; no AppArmor userns restriction).
- Kernel: `CONFIG_USER_NS`, `CONFIG_NET_NS`, `CONFIG_SECCOMP_FILTER`, `CONFIG_CGROUPS`,
  `CONFIG_SECURITY_LANDLOCK` = y; LSMs `capability,landlock,lockdown,yama,apparmor,…`.
- systemd user manager running (257), so `systemd-run --user --scope` works.
- sway 1.10.1: implements `wp_security_context_v1` and hides privileged protocols from
  clients connected through a security context.
- Not installed: `bubblewrap`, `xdg-dbus-proxy` (both in trixie: 0.12.0-1~deb13u1,
  0.1.6-1+deb13u3). No firejail, podman, flatpak.

## Design

### Building blocks

1. **bubblewrap** (`bwrap`): unprivileged namespaces, empty root assembled from explicit
   binds, `no_new_privs`, `--new-session` (blocks TIOCSTI), `--die-with-parent`,
   `--seccomp FD`. Same core Flatpak uses; not setuid on Debian.
2. **systemd user scope** per launch: `systemd-run --user --scope --unit=app-NAME-PID`
   with `MemoryMax`, `CPUQuota`, `TasksMax`. Gives one cgroup per app instance:
   limits, `systemctl --user stop`, and something nftables can match later.
3. **Wayland security context** (GUI profiles only): a tiny helper
   `/usr/share/lpl/wl-sandbox-socket` that connects to sway, creates a listening socket,
   binds it with `wp_security_context_manager_v1.create_listener` (sandbox engine
   `org.lpl.sandbox`, app id `NAME`, instance id), and passes that socket into bwrap as
   `$XDG_RUNTIME_DIR/wayland-0`. sway then refuses the privileged protocols to the app.
   Python with `pywayland` or ~100 lines of C; alternatively package an existing tool
   (`way-secure`). The close-fd is held by `lpl-sandbox` for the app's lifetime.
4. **xdg-dbus-proxy** (only if a profile asks for it): filtered session bus, default
   `--talk=org.freedesktop.Notifications` and nothing else. No system bus ever.
5. **seccomp deny list** compiled once at build time (a small Python script with
   `libseccomp`'s bindings, or a checked-in BPF blob per arch): `ptrace`,
   `process_vm_readv/writev`, `keyctl`, `add_key`, `request_key`, `bpf`,
   `perf_event_open`, `userfaultfd`, `kexec_*`, `init_module`/`finit_module`,
   `mount`/`umount2`/`pivot_root`, `unshare`/`clone*` with namespace flags,
   `ioctl(TIOCSTI)`, `ioctl(TIOCLINUX)`. Return `EPERM`, not kill.

### Profiles

| Profile | Network | Wayland | D-Bus | Typical use |
|---|---|---|---|---|
| `tui` | none | no | no | offline CLI/TUI tools |
| `tui-net` | yes | no | no | CLI clients (chat, feeds, …) |
| `gui` | none | security context | notifications | offline GUI apps |
| `gui-net` | yes | security context | notifications | GUI clients |

Common to all profiles:
- `--unshare-all` (user, ipc, pid, net, uts, cgroup), `--share-net` only for `*-net`.
- `--die-with-parent --new-session --cap-drop ALL`.
- Read-only: `/usr`, `/bin`, `/lib*` symlinks, and from `/etc` only what programs need:
  `passwd`, `group`, `nsswitch.conf`, `hosts`, `resolv.conf` (net profiles), `ssl/`,
  `ca-certificates/`, `localtime`, `fonts/`, `alternatives/`, `ld.so.*`. Not `/etc/lpl`.
- `--proc /proc --dev /dev --tmpfs /tmp --tmpfs /run --tmpfs /var`.
- `$HOME` = `~/.local/share/lpl/sandbox/NAME/home` (created 0700 on first start),
  bound read-write at `/home/phone`. Real home invisible.
- `XDG_RUNTIME_DIR` = an empty tmpfs `/run/user/1000`; only the security-context
  Wayland socket (GUI) and the dbus-proxy socket (if any) are placed in it.
- Environment cleared (`--clearenv`), then set: `HOME`, `PATH=/usr/bin:/bin`, `LANG`,
  `TERM`, `XDG_RUNTIME_DIR`, `WAYLAND_DISPLAY` (GUI), `DBUS_SESSION_BUS_ADDRESS` (if
  proxied), `XDG_*_HOME` under the sandbox home. Never `SWAYSOCK`, `TMUX`,
  `SSH_AUTH_SOCK`, `I3SOCK`.
- Not reachable inside by construction: sway IPC, tmux socket, `phonectl` state and
  locks in `/run/user/1000`, SMS store, `~/.config/lpl`, `~/.ssh`, `~/.claude`, browser
  profile, `~/.local/bin`. (`/usr/local/bin/phonectl` is visible as a file but finds
  no session and has no sockets to talk to; optionally hide `/usr/local` entirely.)

### Manifest fields (new, all optional)

```toml
# ~/.config/lpl/apps/foo.toml
name = "foo"
title = "Foo"
glyph = "f"
command = "foo --bar"           # path inside the sandbox (system /usr or the sandbox home)
type = "gui"
sandbox = "gui-net"             # none (default) | tui | tui-net | gui | gui-net
sandbox_binds = [               # extra host paths, explicit; ro unless "rw:"
  "ro:~/Music",
  "rw:~/Downloads/foo",
]
sandbox_memory = "300M"         # MemoryMax, default 300M
sandbox_cpu = "50%"             # CPUQuota, default 50%
sandbox_tasks = 64              # TasksMax, default 64
```

Validation in `load_apps()`: unknown profile → skip the app with a message (fail closed,
not "run unsandboxed"). `sandbox_binds` entries must be under `$HOME`, must not resolve
(after `realpath`) into a deny list: `~/.config/lpl`, `~/.local/share/lpl`,
`~/.local/state/lpl`, `~/.local/bin`, `~/.ssh`, `~/.claude`, `~/.mozilla`, `~/.gnupg`,
`~/.config/systemd`, shell rc files, `~` itself.

### New files

- `/usr/share/lpl/sandbox.py` (installed as `/usr/local/bin/lpl-sandbox`):
  `lpl-sandbox [--profile P] [--bind SPEC]... [--name NAME] -- COMMAND...`.
  Builds the bwrap argument list, starts dbus-proxy / Wayland helper as needed, execs
  `systemd-run --user --scope -q --collect --unit=app-NAME-$$ -p … -- bwrap … -- CMD`.
  Prints the full bwrap command with `--dry-run` (for debugging and tests).
- `/usr/share/lpl/wl-sandbox-socket` (the security-context helper).
- `/usr/share/lpl/sandbox/seccomp-deny.bpf` (generated at build time per arch).

### Changes to existing files

`/usr/local/bin/phonectl`, `open_app()` (and `load_apps()` validation):

```diff
 def open_app(app, new_session=False, instances=None):
-    name, cmd = app["name"], app["command"]
+    name, cmd = app["name"], app["command"]
+    if app.get("sandbox", "none") != "none":
+        cmd = shlex.join(sandbox_argv(app)) + " -- " + cmd   # lpl-sandbox … -- CMD
     if app["type"] == "gui":
         run(["swaymsg", "exec", cmd])
```

New verbs:
- `phonectl app sandbox NAME --json`: profile, binds, its data dir, running scopes
  (`systemctl --user list-units 'app-NAME-*'`), memory/CPU in use.
- `phonectl app stop NAME`: `systemctl --user stop 'app-NAME-*'`.
- `phonectl app list --json` gains `"sandbox": "PROFILE"`.
- `phonectl user export`: leave `~/.local/share/lpl/sandbox/` out by default (app data,
  may hold logins), like the SMS store; mention it in the list of what was left out.

`/usr/share/lpl/apps/shell.toml`: document the new fields in the header comment.

Packages (system change, user runs it): `apt install bubblewrap xdg-dbus-proxy`, plus
whatever the Wayland helper needs (`python3-pywayland`, or nothing if written in C).

AGENTS.md: a short "Third-party apps" section: give them `sandbox = …`, never bind the
deny-listed paths, `phonectl app sandbox NAME` to inspect.

## Security notes and residual risk

- **Terminal escape sequences:** a sandboxed TUI app still writes to its tmux pane.
  `--new-session` stops TIOCSTI, but OSC 52 (clipboard write), title setting and similar
  reach tmux/foot. Proposal: set tmux `set-clipboard off` for sandboxed windows
  (`tmux new-window … ; set-option -w allow-passthrough off`) and keep
  `allow-passthrough off` globally.
- **Network profiles** can reach anything the phone can, including LAN hosts and the
  laptop over USB (10.66.0.0/…); outbound is policy accept today. See "Later".
- **GUI apps** still see their own windows' input and can draw normal windows that
  mimic other apps; sway's `app_id` from the security context should be shown or
  used in window rules so a sandboxed window can't claim another's identity.
- **Fonts, icons, locale** come from `/usr`: read-only, fine.
- **The user can widen a profile** with `sandbox_binds`; the deny list exists so a
  manifest copied from the internet can't quietly bind the SMS store or `~/.ssh`.
- bwrap's own escape surface: unprivileged userns is already enabled system-wide, so
  this proposal adds no new kernel attack surface for `phone`. Seccomp blocks nested
  namespaces inside the sandbox.

## Rejected alternatives

- **Firejail:** setuid root, large profile language, history of local root bugs.
- **Podman / containers:** images and runtime cost too much RAM and flash for the phone;
  Wayland/tmux integration is awkward.
- **Flatpak:** right answer for apps that ship on Flathub (and it already does the
  Wayland security context), but runtimes cost hundreds of MB and it doesn't cover
  pip/cargo/hand-built tools. Can coexist: a manifest whose `command` is
  `flatpak run …` with `sandbox = "none"`.
- **A Unix user per app (Android-style):** strongest classic separation, but needs root
  for every app, and sharing the Wayland socket and audio across users is messy. Maybe
  later for long-running untrusted daemons.
- **Landlock only:** filesystem rules without namespaces; doesn't hide sockets already
  in the environment or stop TIOCSTI. Could be layered inside bwrap later.

## How to test (once implemented, on the VM first)

1. `lpl-sandbox --profile tui --dry-run -- true` prints the bwrap line; review it.
2. Inside `lpl-sandbox --profile tui -- bash`:
   - `ls ~ /run/user/1000 /tmp` → only sandbox files; `ls ~/.local/share/lpl/sms` fails.
   - `swaymsg -t get_version`, `tmux ls`, `phonectl status` → fail (no sockets).
   - `curl https://example.com` → fails (no network); works under `tui-net`.
   - A TIOCSTI test (`python3 -c 'import fcntl,termios;fcntl.ioctl(0,termios.TIOCSTI,b"x")'`) → EPERM.
   - `unshare -U true`, `strace true` → EPERM.
   - Fork bomb → stops at `TasksMax`; `phonectl app stop NAME` kills the scope.
3. GUI: a test client (`wayland-info` inside `gui`) lists **no**
   `zwlr_screencopy_manager_v1`, `zwp_virtual_keyboard_manager_v1`,
   `zwlr_layer_shell_v1`, `zwlr_data_control_manager_v1`, `zwp_input_method_manager_v2`;
   the same outside the sandbox lists them. `foot` / a GTK app opens and takes input
   from the on-screen keyboard.
4. A manifest with `sandbox_binds = ["rw:~/.ssh"]` or a symlink into the SMS store →
   app skipped with a message.
5. Unknown `sandbox = "typo"` → app skipped, not run unsandboxed.
6. Measure: start time and RSS of `lpl-sandbox --profile tui -- true` vs plain `true`
   (expect tens of ms, a few MB).

## What it affects

- Only apps that set `sandbox`; everything else unchanged.
- `phonectl` (`load_apps`, `open_app`, `app list`, new `app sandbox` / `app stop`,
  `user export`), new files under `/usr/share/lpl/`, two new packages, AGENTS.md and
  the `shell.toml` field docs.
- No change to the lock screen, SSH, PAM, polkit, ModemManager or the firewall.

## Later (separate proposals)

- **Per-app network policy** in `/etc/nftables.conf` output chain, matching the scope's
  cgroup (`socket cgroupv2 level N "user.slice/user-1000.slice/user@1000.service/app.slice/…"`),
  e.g. deny LAN/USB-link destinations for `*-net` apps, or a `net = "internet-only"` field.
- Audio (PipeWire portal / filtered socket) and camera for sandboxed apps.
- `phonectl app install` that fetches a tool into the sandbox home and writes the
  manifest with `sandbox = "tui"` by default.
