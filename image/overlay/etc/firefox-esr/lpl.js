// SPDX-License-Identifier: GPL-3.0-or-later
// Linux Pocket Lab: Firefox ESR system defaults (ADR 0010). Users can override in about:config.
// Less RAM: one content process, no per-site processes (Fission off), no preloaded process.
pref("dom.ipc.processCount", 1);
pref("dom.ipc.processCount.webIsolated", 1);
pref("fission.autostart", false);
pref("dom.ipc.processPrelaunch.enabled", false);
// Read <profile>/chrome/userChrome.css (phonectl links /usr/share/lpl/browser/userChrome.css).
pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
// No first-run / welcome / privacy-notice tabs.
pref("browser.aboutwelcome.enabled", false);
pref("browser.startup.homepage_override.mstone", "ignore");
pref("startup.homepage_welcome_url", "");
pref("datareporting.policy.firstRunURL", "");
pref("datareporting.policy.dataSubmissionEnabled", false);
pref("toolkit.telemetry.reportingpolicy.firstRun", false);
// Plain start page and new tabs (no sponsored tiles, less RAM), no bookmarks bar.
pref("browser.startup.homepage", "about:blank");
pref("browser.newtabpage.enabled", false);
pref("browser.toolbars.bookmarks.visibility", "never");
// No "Open Firefox in Troubleshoot Mode?" after repeated crashes (a session restart
// crashes the open browser): the dialog has another app_id, so phonectl never sees a
// browser window and the user is stuck (seen in the dev VM, 2026-11-28).
pref("toolkit.startup.max_resumed_crashes", -1);
