# Draft: sway 1.10.1 crash in `popup_handle_commit` (layer-shell popup)

Status: **draft, not filed** — for the owner to review (session 11). Found in session 10
(see STATUS.md); worked around in lpl by starting wvkbd with `--hidden`.

**Probably already fixed upstream** (see "Upstream" below): if so, the better place
is Debian (trixie ships 1.10.1) — a bug asking to backport the fix — not a new sway issue.

## Summary

sway 1.10.1 segfaults in `popup_handle_commit` (`sway/desktop/layer_shell.c:366`) when a
layer-shell client with an xdg_popup (wvkbd: layer surface + key-preview popup) is hidden
— its surfaces destroyed — shortly after it started.

## Versions

- sway 1.10.1-2, libwlroots-0.18 0.18.2-3, wvkbd 0.15-1 (`wvkbd-mobintl`) — Debian trixie, amd64
- QEMU/KVM VM, virtio-gpu, `WLR_RENDERER=pixman`; sway started from a tty1 autologin

## How to trigger

1. Start sway; in its config: `exec wvkbd-mobintl -H 280`.
2. About 1 s later send wvkbd `SIGUSR1` (hide), while it is still setting up its
   surfaces (in lpl, two hides came close together: one from a helper script after
   `sleep 1`, one from a watcher at startup).
3. Crashed in about **2 of 7** boots; with wvkbd started `--hidden` (no early hide):
   **0 of 30**.

Not yet reproduced outside our session start (e.g. in a loop of show/hide on a running
sway) — worth trying before filing.

## Crash

Kernel log (sway's build ID `7f95ff96eb15a24f4a7cbf16768c402f0376f989`):

```
sway[468]: segfault at 56461eec3 ip 0000564607142f5f sp 00007fff1e8ec360 error 4
           in sway[27f5f,564607131000+57000]
```

Resolved with Debian's `sway-dbgsym_1.10.1-2_amd64.deb`:

```
$ addr2line -f -C -i -e .../7f95ff96eb15a24f4a7cbf16768c402f0376f989.debug 0x27f5f
popup_handle_commit
sway/desktop/layer_shell.c:366
```

```c
static void popup_handle_commit(struct wl_listener *listener, void *data) {
	struct sway_layer_popup *popup = wl_container_of(listener, popup, commit);
	if (popup->wlr_popup->base->initial_commit) {        /* line 366 */
		popup_unconstrain(popup);
	}
}
```

Only one frame (no core dump was kept; systemd-coredump isn't installed in the image).

## Analysis (likely, not proven)

- The fault address `0x56461eec3` looks like a glibc safe-linking value (a heap address
  `>> 12`), which glibc puts in the first 8 bytes of a *freed* chunk. `base` is the first
  field of `struct wlr_xdg_popup`, so `popup->wlr_popup` most likely points to a freed
  `wlr_xdg_popup`: use-after-free.
- In 1.10.1, `create_popup()` registers the destroy listener on
  `wlr_popup->base->events.destroy` (the xdg_surface) and the commit listener on
  `wlr_popup->base->surface->events.commit` (the wl_surface). If the xdg_popup is
  destroyed before its xdg_surface/wl_surface, sway's `sway_layer_popup` keeps its commit
  listener with a dangling `wlr_popup`, and the next commit crashes.

## Upstream

swaywm/sway commit `0356a020c1c14b4f9e9c3583d6a87dd7764714a2` ("layer-shell: handle popup
reposition for unconstraining", 2026-02-28, fixes #8518; in **1.12**, not in 1.11)
also switches that listener to `wlr_popup->events.destroy` "so that cleanup runs before
wlroots asserts that all popup signal listeners have been removed". That is very likely
the fix for this crash too (not tested: we'd need a sway ≥ 1.12 build).

## Proposed report text (if filed)

> **sway 1.10.1: segfault in popup_handle_commit (layer_shell.c:366) when a layer-shell
> client with a popup is hidden right after start**
>
> On Debian trixie (sway 1.10.1-2, wlroots 0.18.2-3), hiding wvkbd 0.15 (SIGUSR1) about
> 1 s after it starts crashes sway in roughly 2 of 7 sessions. Backtrace (addr2line with
> sway-dbgsym): `popup_handle_commit` at `sway/desktop/layer_shell.c:366`. The fault
> address looks like a freed heap chunk, i.e. `popup->wlr_popup` is used after the
> xdg_popup was destroyed. Upstream commit 0356a020c1 (sway 1.12) moves the destroy
> listener to `wlr_popup->events.destroy`, which looks like the fix. Could it be
> backported to trixie's sway?
