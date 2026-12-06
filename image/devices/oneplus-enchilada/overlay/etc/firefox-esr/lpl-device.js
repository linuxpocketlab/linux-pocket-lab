// SPDX-License-Identifier: GPL-3.0-or-later
// Linux Pocket Lab, OnePlus 6 (6/8 GB RAM): site isolation ON (ADR 0010: per device,
// on for >= 4 GB). Overrides the RAM-saving defaults in lpl.js.
// TODO on device: Debian reads every *.js in /etc/firefox-esr, but the order is not
// documented — check about:config (fission.autostart = true) after the first boot.
pref("fission.autostart", true);
pref("dom.ipc.processCount.webIsolated", 4);   // Firefox's default
