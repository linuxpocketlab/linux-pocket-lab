// SPDX-License-Identifier: CC-BY-SA-4.0
// Linux Pocket Lab: content of the 3D architecture map (index.html draws it).
// After `window.LPL =` this is strict JSON, so tools can read it (check.py).
// Fields, rules and how to update: HOW-TO-UPDATE.md. Then: python3 check.py --write
window.LPL = {
  "snapshot": {
    "date": "2026-12-07",
    "commit": "d891b5a",
    "label": "public repo, the first public release on the phone, image identity, a failing suspend reported"
  },
  "STATUS_INFO": {
    "on-phone": {"label": "Runs on the OnePlus 6", "color": "#3ddc84"},
    "done": {"label": "Built & tested (VM / CI)", "color": "#4aa8ff"},
    "in-progress": {"label": "In progress", "color": "#ffb020"},
    "planned": {"label": "Planned (spec / ADR)", "color": "#8a8f98"}
  },
  "GROUPS": {
    "hardware": {"label": "Hardware target", "color": "#7d8796"},
    "kernel": {"label": "Kernel & boot", "color": "#e07b39"},
    "system": {"label": "System service", "color": "#2bb3a3"},
    "security": {"label": "Session & security", "color": "#d9534f"},
    "compositor": {"label": "Compositor", "color": "#9b6cf0"},
    "ui": {"label": "UI surface", "color": "#33c3f0"},
    "control": {"label": "Control point", "color": "#f2c037"},
    "user": {"label": "User layer", "color": "#ec6fb4"},
    "build": {"label": "Build & test (laptop)", "color": "#5b8def"},
    "ci": {"label": "CI (GitHub Actions)", "color": "#6c63ff"},
    "people": {"label": "People & agents", "color": "#e8e8e8"}
  },
  "FLOWS": {
    "build": {"label": "Build & test", "color": "#5b8def"},
    "deploy": {"label": "Deploy / flash", "color": "#3ddc84"},
    "runtime": {"label": "Runtime", "color": "#a6b0bf"},
    "control": {"label": "phonectl control", "color": "#f2c037"},
    "workflow": {"label": "People & agents", "color": "#ec6fb4"}
  },
  "ADRS": {
    "0001": "Debian base, Mobian approach",
    "0002": "OnePlus 6 as the development phone",
    "0003": "UI stack: sway + foot + tmux, phonectl as single control point",
    "0004": "Connectivity scope: Wi-Fi, then data + SMS; no voice calls",
    "0005": "Dock mode is a future goal; groundwork in the MVP",
    "0006": "AI-assisted contributions are welcome",
    "0007": "Develop the UI in a phone-shaped amd64 VM",
    "0008": "Run debos from its upstream container when the host debos can't",
    "0009": "Project name: light-phone-linux",
    "0010": "Browser: Firefox ESR (vs qutebrowser)",
    "0011": "License: GPL-3.0-or-later (code), CC BY-SA 4.0 (docs)",
    "0012": "Lock screen: PIN entry by touch",
    "0013": "Mobian repo for device packages",
    "0014": "Lock after reboot",
    "0015": "Remote screen: wayvnc, localhost only; in dev images, optional on user images",
    "0016": "Time sync: systemd-timesyncd in all images",
    "0017": "Own status bar and nav bar (gtk-layer-shell); browser overlay on its own workspace",
    "0018": "Power button: lock and screen off; lock before every suspend",
    "0019": "Persistent shell history, SSH host keys made on the first boot, time zone",
    "0020": "On-device agent context and user layer",
    "0021": "Suspend, restart and power off through three sudo rules",
    "0022": "Release image variant for the OnePlus 6: no key, no password, PIN and admin password at first start",
    "0023": "Mobile data and SMS: ModemManager, polkitd that grants nothing, one root helper",
    "0024": "Firewall: nftables, inbound deny by default",
    "0025": "Project name: Linux Pocket Lab (`lpl` stays)",
    "0026": "Sound: PipeWire + WirePlumber as user services, routing by the card's UCM profile"
  },
  "zones": {
    "stack": {
      "title": "On the phone: the software stack",
      "origin": [0, 0, 0],
      "size": [26, 12],
      "gap": 3.2,
      "layers": [
        {
          "id": "L0",
          "title": "Hardware targets",
          "sub": "where the same image runs",
          "group": "hardware"
        },
        {
          "id": "L1",
          "title": "Kernel & boot",
          "sub": "Mobian kernel on the phone, Debian kernel in VMs",
          "group": "kernel"
        },
        {
          "id": "L2",
          "title": "Debian trixie + system services",
          "sub": "systemd, networking, SSH, power, audio",
          "group": "system"
        },
        {
          "id": "L3",
          "title": "Session & security",
          "sub": "autologin, lock screen, sudo",
          "group": "security"
        },
        {
          "id": "L4",
          "title": "Compositor",
          "sub": "sway: outputs, workspaces, hotplug",
          "group": "compositor"
        },
        {
          "id": "L5",
          "title": "UI surfaces",
          "sub": "bars, terminal, browser, keyboard",
          "group": "ui"
        },
        {
          "id": "L6",
          "title": "User layer",
          "sub": "~/.config/lpl: personal, versioned, portable",
          "group": "user"
        }
      ]
    },
    "laptop": {
      "title": "Laptop: repo, build & test",
      "origin": [-33, 6, 1],
      "size": [19, 15],
      "group": "build",
      "summary": "The development host. The repo is the project's memory; images are built here with debos and tested in VMs, then synced or flashed to the phone."
    },
    "ci": {
      "title": "CI: GitHub Actions",
      "origin": [-33, 15, -13],
      "size": [13, 5],
      "group": "ci",
      "summary": "GitHub Actions on a KVM-capable runner. `main` must always build and pass `make test`."
    },
    "team": {
      "title": "People & agents",
      "origin": [-33, 15, 15],
      "size": [17, 5],
      "group": "people",
      "summary": "Who does what. ADRs written by agents are \"proposed\" until the owner accepts them; a human reviews every change."
    }
  },
  "phonectl": {
    "id": "phonectl",
    "title": "phonectl",
    "from": 2,
    "to": 6,
    "at": [0, 0],
    "status": "on-phone",
    "group": "control",
    "summary": "The single control point. The nav bar, key bindings, hooks, scripts and agents all call `phonectl <verb>`. A new behaviour means a new verb; anything you can't do through phonectl counts as a bug.",
    "details": [
      "One Python 3 file, stdlib only (~3,800 lines): /usr/local/bin/phonectl.",
      "Verbs that report state support --json (machine-readable for agents).",
      "Talks to sway over IPC (swaymsg), to iwd, mako and ModemManager over D-Bus, starts lock.py, wayvnc and the bars.",
      "The golden rings show which verbs act on each layer of the stack."
    ],
    "files": ["image/overlay/usr/local/bin/phonectl"],
    "adrs": ["0003"],
    "rings": {
      "2": {
        "title": "System verbs",
        "verbs": [
          "wifi status|on|off|list|connect (no root: an iwd agent)",
          "bt on|off|status",
          "modem status [--json]",
          "data on|off|status|roaming on|off|apn NAME",
          "sms list|read ID|delete ID|watch",
          "sim unlock",
          "battery [--json] (average from the charge counter)",
          "brightness get|set N|+N|-N",
          "volume get|set N|+N|-N|mute|unmute",
          "suspend",
          "power inhibit [--why TEXT] -- CMD (no suspend by itself while CMD runs)",
          "sleep on|off|status (suspend when locked; the Sleep tile)",
          "power restart|off",
          "timezone [NAME]",
          "status --json",
          "debug snapshot"
        ]
      },
      "3": {
        "title": "Security verbs",
        "verbs": [
          "lock [--on-start]",
          "power button|blank|wake|status (lock + screen off)",
          "setup | setup status (first start: admin password)",
          "ssh keys|import gh:USER|remove FP|pair (keys in root's file)",
          "firewall status [--json]"
        ]
      },
      "4": {
        "title": "Compositor verbs",
        "verbs": [
          "display list|internal|on|off",
          "watch (hotplug events)",
          "hook EVENT",
          "reload",
          "mode phone|desk (desk: planned)"
        ]
      },
      "5": {
        "title": "UI verbs",
        "verbs": [
          "bar run|status|restart",
          "quick show|hide|toggle|status",
          "term (the main terminal)",
          "font bigger|smaller|set N|get",
          "win list|next|prev|go N",
          "app list|open NAME [--focus|--new]|menu|pick",
          "kbd show|hide|toggle|restart",
          "browser toggle|show|open URL|window|status",
          "notify / notify list|dismiss",
          "vnc on|off|status",
          "screen, screenshot"
        ]
      },
      "6": {
        "title": "User-layer verbs",
        "verbs": ["user init", "user export [FILE]", "user import FILE"]
      }
    }
  },
  "nodes": [
    {
      "id": "hw-op6",
      "zone": "stack",
      "layer": 0,
      "at": [-8, 0],
      "w": 6,
      "h": 1.4,
      "group": "hardware",
      "status": "on-phone",
      "title": "OnePlus 6 (enchilada)",
      "summary": "The development phone: Snapdragon 845, 8 GB RAM, 128 GB. It runs our own image since session 18.",
      "details": [
        "Working: terminal, touch, on-screen keyboard, Wi-Fi, SSH over USB and Wi-Fi, battery, speaker, browser, lock + power button, suspend/resume, quick settings.",
        "Runs the first public release (`cabebfa`, flashed 2026-12-07 from its release assets): kernel 6.18.65-1 and the explicit package list.",
        "Flashed with fastboot: boot.img into the boot slot, the root filesystem into userdata (grown on first boot to ~109 GB).",
        "Open: dark screen at power-on (press Power twice), the sound card sometimes missing after a boot (workaround on), an occasional CrashDump reboot."
      ],
      "files": [
        "image/devices/oneplus-enchilada/",
        "docs/flashing-oneplus6.md",
        "docs/first-boot-checklist.md"
      ],
      "adrs": ["0002", "0013"]
    },
    {
      "id": "hw-vm",
      "zone": "stack",
      "layer": 0,
      "at": [1, 0],
      "w": 5,
      "h": 1.2,
      "group": "hardware",
      "status": "done",
      "title": "amd64 dev VM (QEMU + KVM)",
      "summary": "A phone-shaped VM (1080×2280, scale 2.5) on the laptop: the fast loop for UI work.",
      "details": [
        "`make vm` opens it in a window; `make test` boots it headless and runs the smoke checks (184 on 2026-12-01).",
        "Starts unlocked (lock_on_start=no) and uses wlroots' software renderer (pixman).",
        "QMP socket: tests type and tap into it; a second virtual output tests dock-mode pinning.",
        "An Intel HDA sound card to a silent backend (PipeWire has a real card to drive, ADR 0026).",
        "No backlight or Bluetooth: tests use stand-ins for those (tests/fake-hw.py)."
      ],
      "files": ["image/amd64-vm.yaml", "scripts/run-vm.sh", "tests/smoke.sh"],
      "adrs": ["0007"]
    },
    {
      "id": "hw-arm64",
      "zone": "stack",
      "layer": 0,
      "at": [8.5, 0],
      "w": 5,
      "h": 1.2,
      "group": "hardware",
      "status": "done",
      "title": "arm64 QEMU (virt, emulated)",
      "summary": "Checks that the same root filesystem builds and boots on arm64, before it reaches the phone.",
      "details": [
        "`make image-arm64` + `make test-arm64`: same UI, emulated CPU, slow (8–15 min build).",
        "Runs weekly in CI (Mondays) and by hand before flashing."
      ],
      "files": ["image/arm64-qemu.yaml", "tests/smoke-arm64.sh"],
      "adrs": []
    },
    {
      "id": "k-mobian",
      "zone": "stack",
      "layer": 1,
      "at": [-10, -3.8],
      "group": "kernel",
      "status": "on-phone",
      "title": "Mobian sdm845 kernel",
      "summary": "The phone's kernel comes from Mobian's apt repository: linux-image-6.18-sdm845, pinned to 6.18.65-1 (6.18.61-1 until Mobian dropped it on 2026-12-05).",
      "details": [
        "We keep our own copy of the pinned .deb and its source package (a release of this repo): the build takes Mobian's while Mobian has that version, else ours (see Mobian allow-list & pins).",
        "One DTB property is ours: USB 2 LPM off for the USB controller (dtb-quirks.py, run by the kernel hook zy-lpl-dtb before Mobian's zz-qcom-bootimg); without it the USB network dropped after minutes.",
        "6.12.117 had shown UFS storage errors; 6.18.61 passed a soak with 0 storage errors and replaced 6.12 on 2026-11-30; 6.18.65-1 flashed 2026-12-05, on-phone checks clean, overnight soak passed (~31 mA, no self-wake, no storage errors).",
        "New with 6.18: the sound card is sometimes missing after a boot (about 1 in 10); see Audio.",
        "check-oneplus6 enforces the pinned version in the boot image and the rootfs."
      ],
      "files": [
        "image/devices/oneplus-enchilada/overlay/etc/apt/preferences.d/lpl-mobian",
        "image/devices/oneplus-enchilada/overlay/usr/share/lpl/dtb-quirks.py",
        "image/devices/oneplus-enchilada/overlay/etc/kernel/postinst.d/zy-lpl-dtb",
        "docs/notes/mobian-kernel-6.18.61-no-sound-card.md"
      ],
      "adrs": ["0001", "0013"]
    },
    {
      "id": "k-bootimg",
      "zone": "stack",
      "layer": 1,
      "at": [-5, -3.8],
      "group": "kernel",
      "status": "on-phone",
      "title": "Android boot image",
      "summary": "boot.img built like Mobian's: kernel + appended OnePlus 6 device tree + initrd, header v0, page 4096.",
      "details": [
        "Made by mkbootimg in the image chroot (bootimg.sh). Kernel and DTB are byte-identical to Mobian's.",
        "Command line: mobile.root=UUID=…, console=tty0 (the scale moved to device.conf).",
        "On the phone, qcom-phone-utils' kernel hook zz-qcom-bootimg rebuilds it at every kernel install, after our zy-lpl-dtb.",
        "The root filesystem is cut to a multiple of 4096 bytes so fastboot accepts it for userdata."
      ],
      "files": [
        "image/devices/oneplus-enchilada/bootimg.sh",
        "image/devices/oneplus-enchilada/oneplus-enchilada.yaml"
      ],
      "adrs": ["0013"]
    },
    {
      "id": "k-initramfs",
      "zone": "stack",
      "layer": 1,
      "at": [0, -3.8],
      "group": "kernel",
      "status": "on-phone",
      "title": "initramfs",
      "summary": "Early boot: finds the root filesystem (mobile-root scripts) and brings up the display.",
      "details": [
        "Own hook lpl-display adds the panel driver (panel-samsung-sofef00): without it the screen stayed on the logo.",
        "busybox included; the root is grown at first boot (x-systemd.growfs).",
        "qcom-phone-utils adds its mobile-root scripts and qcom-firmware hook. Since the trim no dmsetup hook (no device mapper in our boot)."
      ],
      "files": ["image/devices/oneplus-enchilada/overlay/etc/initramfs-tools/hooks/lpl-display"],
      "adrs": []
    },
    {
      "id": "k-juicer",
      "zone": "stack",
      "layer": 1,
      "at": [5, -3.8],
      "group": "kernel",
      "status": "on-phone",
      "title": "droid-juicer (first boot)",
      "summary": "On the first boot it copies the phone's firmware from the Android partitions, rewrites the boot slot and reboots.",
      "details": [
        "Our drop-ins make it wait for udev to see the Android partitions and load the FAT driver first (a module in 6.18).",
        "That's why the first full boot must come from a flashed boot slot, not `fastboot boot`."
      ],
      "files": [
        "image/devices/oneplus-enchilada/overlay/etc/systemd/system/droid-juicer.service.d/lpl-wait-for-partitions.conf"
      ],
      "adrs": []
    },
    {
      "id": "k-debian",
      "zone": "stack",
      "layer": 1,
      "at": [10, -3.8],
      "group": "kernel",
      "status": "done",
      "title": "Debian kernel (VMs)",
      "summary": "The VMs use Debian's own kernel (6.12 from trixie-security), booted directly by QEMU without a bootloader.",
      "details": [
        "The image build copies vmlinuz + initrd to out/; run-vm.sh passes them to QEMU with lpl.mode / lpl.scale."
      ],
      "files": ["image/rootfs.yaml", "scripts/run-vm.sh"],
      "adrs": ["0007"]
    },
    {
      "id": "s-apt",
      "zone": "stack",
      "layer": 2,
      "at": [-10, -3.8],
      "group": "system",
      "status": "on-phone",
      "title": "Debian trixie base",
      "summary": "Plain Debian 13 (trixie) from Debian's own sources: trixie, trixie-updates, trixie-security.",
      "details": [
        "Built by debos from image/rootfs.yaml, shared by every target.",
        "Shell + Python stdlib only for our own code; Debian packages over custom builds.",
        "apt retries downloads (Acquire::Retries 3). git is in all images (ADR 0020).",
        "Image package list written to /usr/share/lpl/image-packages.txt."
      ],
      "files": ["image/rootfs.yaml"],
      "adrs": ["0001"]
    },
    {
      "id": "s-pins",
      "zone": "stack",
      "layer": 2,
      "at": [-5, -3.8],
      "group": "system",
      "status": "on-phone",
      "title": "Mobian allow-list & pins",
      "summary": "Device images add Mobian's repo, but Debian wins everywhere except the allow-listed packages: 2 since the trim (the kernel and alsa-ucm-conf), each pinned to one version.",
      "details": [
        "Our copy of each pinned package (.deb + source package) is kept as a GitHub release of this repo, checksums in pinned-packages.txt: install-pinned.sh takes Mobian's when Mobian's signed index still has that version with our checksum, else our copy, else the build fails.",
        "check-mobian-origin.py fails the build if anything else comes from Mobian.",
        "Keyring from Debian's mobian-archive-keyring package."
      ],
      "files": [
        "image/devices/oneplus-enchilada/setup-mobian-apt.sh",
        "image/devices/oneplus-enchilada/check-mobian-origin.py",
        "image/devices/oneplus-enchilada/pinned-packages.txt",
        "image/devices/oneplus-enchilada/install-pinned.sh",
        "scripts/fetch-pinned.sh"
      ],
      "adrs": ["0013"]
    },
    {
      "id": "s-wifi",
      "zone": "stack",
      "layer": 2,
      "at": [0, -3.8],
      "group": "system",
      "status": "on-phone",
      "title": "Wi-Fi: iwd",
      "summary": "iwd in every image, with its own DHCP. NetworkManager is not in images since the trim (masked on the phone's bring-up image).",
      "details": [
        "`phonectl wifi status|on|off|list|connect`: state over iwd's D-Bus API; on / off is the radio switch (rfkill).",
        "Connecting needs no root: phonectl hands the passphrase to iwd as its agent over D-Bus, and iwd saves the network itself.",
        "Tested in CI with two mac80211_hwsim radios (one acts as the access point)."
      ],
      "files": [
        "image/overlay/etc/iwd/main.conf",
        "image/devices/oneplus-enchilada/setup-wifi.sh",
        "tests/wifi-hwsim.sh"
      ],
      "adrs": ["0013"]
    },
    {
      "id": "s-net",
      "zone": "stack",
      "layer": 2,
      "at": [5, -3.8],
      "group": "system",
      "status": "on-phone",
      "title": "networkd + resolved",
      "summary": "systemd-networkd for wired/USB links, systemd-resolved for DNS.",
      "details": [
        "VM: 20-wired.network. Phone: 10-usb0.network for the USB link.",
        "No LLMNR or multicast DNS. The mobile link isn't networkd's: modem.py sets it up and gives resolved its DNS servers."
      ],
      "files": [
        "image/overlay/etc/systemd/network/20-wired.network",
        "image/devices/oneplus-enchilada/overlay/etc/systemd/network/10-usb0.network",
        "image/overlay/etc/systemd/resolved.conf.d/lpl.conf"
      ],
      "adrs": []
    },
    {
      "id": "s-time",
      "zone": "stack",
      "layer": 2,
      "at": [10, -3.8],
      "group": "system",
      "status": "on-phone",
      "title": "Time sync",
      "summary": "systemd-timesyncd in all images; time zone from the build machine (a release phone asks at its first start), changed with `phonectl timezone`. Before the first sync the clock starts at the image's build time.",
      "details": [],
      "files": ["image/rootfs.yaml"],
      "adrs": ["0016", "0019"]
    },
    {
      "id": "s-ssh",
      "zone": "stack",
      "layer": 2,
      "at": [-10, 3.8],
      "group": "system",
      "status": "on-phone",
      "title": "OpenSSH, keys only",
      "summary": "The only remote access. Passwords are refused; the laptop's key is injected at build time.",
      "details": [
        "Host keys are made on the first boot (lpl-ssh-keys.service); they used to be baked into the image, the same on every phone.",
        "Root may log in with the laptop's key only (prohibit-password), in the owner's own builds: `make sync` and the tests use it. Release images get no key: the owner adds one on the phone (`phonectl ssh import | pair`, admin password)."
      ],
      "files": [
        "image/overlay/etc/ssh/sshd_config.d/lpl.conf",
        "image/overlay/etc/systemd/system/lpl-ssh-keys.service"
      ],
      "adrs": ["0019", "0020"]
    },
    {
      "id": "s-usb",
      "zone": "stack",
      "layer": 2,
      "at": [-5, 3.8],
      "group": "system",
      "status": "on-phone",
      "title": "SSH over USB gadget",
      "summary": "Plug the phone in and it appears as a USB network card: phone 10.66.0.1, laptop gets an address by DHCP.",
      "details": [
        "Our own configfs CDC-ECM gadget (lpl-usb-gadget.service); it releases the kernel's built-in g_ether first.",
        "Mobian's NetworkManager-based variant isn't installed since the trim (masked on the phone's bring-up image). Tested in `make test` with dummy_hcd.",
        "USB 2 LPM is off in the DTB (session 43): the link no longer gets stuck after minutes. While netconsole is on, the gadget is left up at shutdown."
      ],
      "files": [
        "image/devices/oneplus-enchilada/overlay/usr/share/lpl/usb-gadget.sh",
        "image/devices/oneplus-enchilada/overlay/etc/systemd/system/lpl-usb-gadget.service",
        "tests/usb-gadget.sh"
      ],
      "adrs": []
    },
    {
      "id": "s-power",
      "zone": "stack",
      "layer": 2,
      "at": [0, 3.8],
      "group": "system",
      "status": "on-phone",
      "title": "Power key & sleep",
      "summary": "logind leaves the short press to sway; lpl-sleep.service locks before every suspend and refuses it if the lock fails. Locked with the screen off on battery, the phone suspends after 30 s.",
      "details": [
        "Suspend when locked (ADR 0018, amended): `phonectl power blank` starts a waiter that lives while the screen is off; on battery, with no `phonectl power inhibit` held, it suspends after `suspend_delay`. Woken with the screen off, it suspends again. No daemon. Suspended: about 35 mA with data on, against 155 mA awake.",
        "After a resume the screen stays as it was; Power switches it on. An SMS doesn't wake the phone (the watcher looks at each resume).",
        "`phonectl suspend`, `power restart|off`: through three exact sudo rules, since logind refuses them to `phone` (ADR 0021; polkit, installed for mobile data, grants nothing).",
        "Polish on the phone (session 39): no text-console flash (VT switching locked while asleep), one Power press wakes the screen (the wake IRQ is read), the modem's data path (IPA) no longer wakes it, the USB gadget is reset on unplug. Locked hour: ~28 mA, no self-wake.",
        "The quick settings' Sleep tile (`phonectl sleep on|off`) switches it per user (`suspend_when_locked` in ~/.config/lpl/device.conf); synced to the phone in session 41.",
        "Two automatic suspends in a row that leave the phone awake: a \"Phone can't sleep\" notification and `suspend_failing` in `phonectl power status`, from the kernel's suspend_stats. Report only, no recovery (VM-tested).",
        "A long press still powers off (logind)."
      ],
      "files": [
        "image/overlay/etc/systemd/logind.conf.d/lpl-power-key.conf",
        "image/overlay/etc/systemd/system/lpl-sleep.service",
        "image/overlay/usr/share/lpl/sleep-hook.sh"
      ],
      "adrs": ["0018", "0021"]
    },
    {
      "id": "s-audio",
      "zone": "stack",
      "layer": 2,
      "at": [5, 3.8],
      "group": "system",
      "status": "on-phone",
      "title": "Audio: PipeWire + WirePlumber",
      "summary": "PipeWire, WirePlumber and pipewire-pulse as the phone user's services; the card's UCM profile does the routing: speaker, the headphones while plugged in, the mics. `phonectl volume` goes through `wpctl`; idle devices close after 5 s.",
      "details": [
        "Proposed (ADR 0026). On the OnePlus 6 installed by hand until the next flash: browser sound, the jack switch, mics, sound after a resume checked by the owner. Open: the bottom mic is silent while the jack is in, the headset's mic records nothing, garbled sound once after a resume.",
        "One WirePlumber rule: headphone outputs outrank the speaker. No realtime priority (no RTKit).",
        "lpl-adsp-link.service: on 6.18 the audio DSP's QRTR link is sometimes dead after a boot (no sound card); the service reconnects it and WirePlumber takes the card when it appears. Cause unknown.",
        "About 21 MB RAM (PSS) for the three processes; no wakeups while idle.",
        "OnePlus 6: no saved mixer state (alsactl init at boot, nothing stored): a restored WCD934x state lost the HiFi profile, leaving only Voice Call. `phonectl volume --json` reports that case (voice_call_only)."
      ],
      "files": [
        "image/overlay/etc/wireplumber/wireplumber.conf.d/50-lpl.conf",
        "image/overlay/etc/pipewire/client.conf.d/50-lpl.conf",
        "image/overlay/usr/share/lpl/sound-test.html",
        "image/devices/oneplus-enchilada/overlay/usr/share/lpl/adsp-link.sh",
        "image/devices/oneplus-enchilada/overlay/etc/systemd/system/lpl-adsp-link.service",
        "image/devices/oneplus-enchilada/overlay/etc/udev/rules.d/90-alsa-restore.rules",
        "image/devices/oneplus-enchilada/overlay/etc/systemd/system/alsa-restore.service.d/lpl-no-saved-state.conf",
        "docs/notes/mobian-kernel-6.18.61-no-sound-card.md"
      ],
      "adrs": ["0013", "0026"]
    },
    {
      "id": "s-qcom",
      "zone": "stack",
      "layer": 2,
      "at": [10, 3.8],
      "group": "system",
      "status": "on-phone",
      "title": "Qualcomm services",
      "summary": "rmtfs, tqftpserv, pd-mapper and firmware: on SDM845 Wi-Fi firmware runs on the modem DSP, so these are needed for Wi-Fi.",
      "details": [
        "Named one by one in the device recipe's explicit list since the trim (all kept: rmtfs, tqftpserv, pd-mapper, qrtr-tools; firmware-qcom-soc, firmware-atheros), each with its reason."
      ],
      "files": ["image/devices/oneplus-enchilada/oneplus-enchilada.yaml"],
      "adrs": ["0013"]
    },
    {
      "id": "s-trim",
      "zone": "stack",
      "layer": 2,
      "at": [-10, 0],
      "group": "system",
      "status": "on-phone",
      "title": "Explicit device package list",
      "summary": "The trim (ADR 0013 phase 1): no Mobian metapackage and no NetworkManager, each device package named with its reason; the modem packages stay (mobile data). On the phone since 2026-12-05.",
      "details": [
        "Recorded read-only on the phone first (units, modules, firmware, hooks).",
        "Dropped: qcom-support-common, mobian-tweaks-common, mobile-tweaks-common, mobile-usb-networking, NetworkManager, make-dynpart-mappings, libdrm-freedreno1. ModemManager's quick suspend/resume became our drop-in."
      ],
      "files": [
        "docs/notes/oneplus6-package-list.md",
        "image/devices/oneplus-enchilada/oneplus-enchilada.yaml",
        "image/devices/oneplus-enchilada/overlay/etc/systemd/system/ModemManager.service.d/lpl-quick-resume.conf"
      ],
      "adrs": ["0013", "0023"]
    },
    {
      "id": "k-netconsole",
      "zone": "stack",
      "layer": 1,
      "at": [-5, 3.8],
      "group": "kernel",
      "status": "on-phone",
      "title": "netconsole (dev images)",
      "summary": "The kernel log over the USB network to the laptop as it is printed, for the last lines before a CrashDump. Dev images only, off by default; never in a release image.",
      "details": [
        "Phone, as root: netconsole.sh on|off|status (netconsole= in device.conf; lpl-netconsole.service switches it on whenever usb0 appears). Laptop: `make netconsole` writes out/netconsole/.",
        "On the phone since 2026-12-05: a restart came through whole. USB only: nothing is sent while the phone is unplugged."
      ],
      "files": [
        "image/devices/oneplus-enchilada/overlay-dev/usr/share/lpl/netconsole.sh",
        "image/devices/oneplus-enchilada/overlay-dev/etc/systemd/system/lpl-netconsole.service",
        "scripts/netconsole-listen.py",
        "tests/netconsole.sh"
      ],
      "adrs": ["0013"]
    },
    {
      "id": "s-bt",
      "zone": "stack",
      "layer": 2,
      "at": [5, 0],
      "group": "system",
      "status": "on-phone",
      "title": "Bluetooth switch",
      "summary": "`phonectl bt on|off|status`: the Bluetooth radio on or off (rfkill; systemd keeps the state across reboots). A tile in quick settings.",
      "details": [],
      "files": ["image/overlay/usr/local/bin/phonectl"],
      "adrs": []
    },
    {
      "id": "s-backlight",
      "zone": "stack",
      "layer": 2,
      "at": [10, 0],
      "group": "system",
      "status": "on-phone",
      "title": "Screen backlight",
      "summary": "`phonectl brightness` in percent, through logind's SetBrightness: `phone` is not in the video group.",
      "details": ["The slider in quick settings uses it."],
      "files": ["image/overlay/usr/local/bin/phonectl"],
      "adrs": ["0020"]
    },
    {
      "id": "x-autologin",
      "zone": "stack",
      "layer": 3,
      "at": [-10, -3.8],
      "group": "security",
      "status": "on-phone",
      "title": "tty1 autologin",
      "summary": "getty logs user `phone` in on tty1; the login shell starts the session. No display manager.",
      "details": [
        "If sway exits, getty restarts the whole session (and the lock comes first again)."
      ],
      "files": [
        "image/overlay/etc/systemd/system/getty@tty1.service.d/autologin.conf",
        "image/overlay/etc/profile.d/lpl-session.sh"
      ],
      "adrs": ["0014"]
    },
    {
      "id": "x-session",
      "zone": "stack",
      "layer": 3,
      "at": [-5, -3.8],
      "group": "security",
      "status": "on-phone",
      "title": "session.sh",
      "summary": "Prepares the session and execs sway: writes output.conf, runs `phonectl user init`, adds ~/.local/bin to PATH, sets a UTF-8 locale.",
      "details": [
        "Keeps the last three sway logs (~/.cache/sway.log.1..3) for debugging.",
        "LANG=C.UTF-8 unless the system sets a locale (without one, tmux showed non-ASCII as `_`)."
      ],
      "files": [
        "image/overlay/usr/share/lpl/session.sh",
        "image/overlay/usr/share/lpl/session-files.sh"
      ],
      "adrs": []
    },
    {
      "id": "x-devconf",
      "zone": "stack",
      "layer": 3,
      "at": [0, -3.8],
      "group": "security",
      "status": "on-phone",
      "title": "device.conf",
      "summary": "Per-device settings in key=value form: built-in output, lock_on_start, notch height, browser preload, VNC behind the lock.",
      "details": [
        "System file /etc/lpl/device.conf (the device image replaces it).",
        "The user layer can override a few keys (suspend_when_locked, suspend_delay, lock_screen_timeout, …), but never lock_on_start or vnc_while_locked. `phonectl sleep` writes one of them there."
      ],
      "files": [
        "image/overlay/etc/lpl/device.conf",
        "image/devices/oneplus-enchilada/overlay/etc/lpl/device.conf"
      ],
      "adrs": ["0005", "0014", "0020"]
    },
    {
      "id": "x-lockstart",
      "zone": "stack",
      "layer": 3,
      "at": [5, -3.8],
      "group": "security",
      "status": "on-phone",
      "title": "Lock on start",
      "summary": "Device images start at the PIN pad. The terminal and the bars appear only after the lock holds, and nothing appears if locking fails (fail closed).",
      "details": [
        "sway's $term is `phonectl lock --on-start && foot …`; the VM sets lock_on_start=no."
      ],
      "files": ["image/overlay/etc/lpl/sway/config"],
      "adrs": ["0014"]
    },
    {
      "id": "x-lock",
      "zone": "stack",
      "layer": 3,
      "at": [10, -3.8],
      "group": "security",
      "status": "on-phone",
      "title": "Lock screen (lock.py)",
      "summary": "Our own touch PIN pad: GTK 3 + ext-session-lock, in one Python file. It sits above every other surface.",
      "details": [
        "Keypad on the built-in screen, blank surfaces on the others; a hardware keyboard works too.",
        "Ignores taps while the screen is off. If it gets killed, sway stays locked (red) until a new locker asks for the PIN.",
        "After the unlock the keyboard goes back to the window that had it (a tap on the pad used to leave it on the workspace).",
        "Shown with the screen on and no touch or key for `lock_screen_timeout` s (30; 0 = never), it switches the screen off as Power does, so the phone can suspend; not while choosing the first PIN (session 41, VM-tested). A long entry no longer kills it (the dots ellipsize).",
        "First start of a release image (on the phone since 2026-12-06): asks for a new PIN (6+ digits) twice and sets it through first-start.py, then unlocks; the terminal then runs `phonectl setup` for the admin (root) password and the time zone, and nothing else opens until the password is set."
      ],
      "files": ["image/overlay/usr/share/lpl/lock.py", "image/overlay/usr/share/lpl/first-start.py"],
      "adrs": ["0012", "0014", "0022"]
    },
    {
      "id": "x-pam",
      "zone": "stack",
      "layer": 3,
      "at": [10, 3.8],
      "group": "security",
      "status": "on-phone",
      "title": "PAM + faillock",
      "summary": "The PIN is checked by PAM (service lpl-lock). Wrong PINs persist, so the growing delay (5 s doubling, max 5 min) survives a restart of the locker.",
      "details": [],
      "files": ["image/overlay/etc/pam.d/lpl-lock"],
      "adrs": ["0012"]
    },
    {
      "id": "x-sudo",
      "zone": "stack",
      "layer": 3,
      "at": [5, 3.8],
      "group": "security",
      "status": "on-phone",
      "title": "sudo policy",
      "summary": "sudo asks for root's password (the admin password), every time. Without a password, only exact commands: `phonectl timezone`, suspend, restart, power off, the first-start helper (PIN, admin password; only on a release image's first start) and the modem helper (data on or off, roaming, APN, delete an SMS, one SIM PIN attempt).",
      "details": [
        "Why: any process of `phone` can guess the 4-digit PIN quickly, but can't test root's password.",
        "Rate limit through /etc/pam.d/lpl-sudo (5 wrong in 15 min → 10 min lock).",
        "`phone` is out of the input/video groups: its processes can't read the touchscreen or keyboards.",
        "Root's password is set by the owner on the device; images ship with root locked.",
        "Kernel hardening in every image (sysctl.d): no keystroke injection into a terminal (TIOCSTI off) and ptrace only on one's own children, so a process of `phone` can't attach to the lock screen, the terminal or the browser."
      ],
      "files": [
        "image/overlay/etc/sudoers.d/50-lpl",
        "image/overlay/etc/pam.d/lpl-sudo",
        "image/overlay/etc/sysctl.d/90-lpl-hardening.conf"
      ],
      "adrs": ["0020", "0021", "0022", "0023"]
    },
    {
      "id": "x-history",
      "zone": "stack",
      "layer": 3,
      "at": [0, 3.8],
      "group": "security",
      "status": "on-phone",
      "title": "Shell history & bashrc",
      "summary": "History is written after every command, so it survives a power-off; the system bashrc is shared by every image.",
      "details": [],
      "files": ["image/overlay/usr/share/lpl/bashrc"],
      "adrs": ["0019"]
    },
    {
      "id": "x-crypt",
      "zone": "stack",
      "layer": 3,
      "at": [-5, 3.8],
      "group": "security",
      "status": "planned",
      "ghost": true,
      "title": "Disk encryption (phase 2)",
      "summary": "Planned: an encrypted disk unlocked at boot (unl0kr). Until then, someone who has the phone can read its data.",
      "details": [],
      "files": [],
      "adrs": ["0014"]
    },
    {
      "id": "x-agentuser",
      "zone": "stack",
      "layer": 3,
      "at": [-10, 3.8],
      "group": "security",
      "status": "planned",
      "ghost": true,
      "title": "Separate agent account",
      "summary": "Planned: agents get their own user account (needs its own ADR) before they ever run unattended.",
      "details": [],
      "files": [],
      "adrs": ["0020"]
    },
    {
      "id": "c-sway",
      "zone": "stack",
      "layer": 4,
      "at": [-6, -3.8],
      "w": 6,
      "group": "compositor",
      "status": "on-phone",
      "title": "sway compositor",
      "summary": "The Wayland compositor and the root of the session: it starts the terminal, the bars, the keyboard, mako and the hotplug watcher.",
      "details": [
        "Config in /etc/lpl/sway/config; user additions from ~/.config/lpl/sway.d/*.",
        "Key bindings for a hardware keyboard (Super+Enter, +k, +n/+p, +space, +b) all call phonectl.",
        "The power button is bound --locked: it works on the lock screen too.",
        "The volume keys (`phonectl volume +5` / `-5`) are not --locked: they do nothing while the PIN pad is up."
      ],
      "files": ["image/overlay/etc/lpl/sway/config"],
      "adrs": ["0003"]
    },
    {
      "id": "c-output",
      "zone": "stack",
      "layer": 4,
      "at": [5, -3.8],
      "w": 5,
      "group": "compositor",
      "status": "on-phone",
      "title": "Outputs & pinning",
      "summary": "The built-in screen is found automatically (DSI/eDP first). Phone-only UI stays pinned to it when another display appears.",
      "details": [
        "Pinned: workspace 1 (terminal), the browser workspace, the bars, the on-screen keyboard.",
        "Scale and mode apply only to the built-in output. `phonectl display` lists and turns outputs on or off."
      ],
      "files": ["image/overlay/usr/share/lpl/session-files.sh"],
      "adrs": ["0005"]
    },
    {
      "id": "c-watch",
      "zone": "stack",
      "layer": 4,
      "at": [-6, 3.8],
      "group": "compositor",
      "status": "on-phone",
      "title": "Hotplug watcher",
      "summary": "`phonectl watch` follows sway's output and input events and fires hooks. It hides the on-screen keyboard while a real keyboard is connected.",
      "details": [
        "Events: on-display-connect / -disconnect NAME, on-keyboard-connect / -disconnect NAME."
      ],
      "files": ["image/overlay/usr/local/bin/phonectl"],
      "adrs": ["0005"]
    },
    {
      "id": "c-hooks",
      "zone": "stack",
      "layer": 4,
      "at": [5, 3.8],
      "group": "compositor",
      "status": "on-phone",
      "title": "Hooks",
      "summary": "Executables in hooks/<event>.d/, run by `phonectl hook <event>`. System hooks live in /usr/share/lpl, user hooks in ~/.config/lpl.",
      "details": [
        "Example: on-display-connect.d/10-log writes to the journal (tag lpl-hook).",
        "`on-sms ID`: once for each new received SMS (VM-tested, not on the phone)."
      ],
      "files": ["image/overlay/usr/share/lpl/hooks/"],
      "adrs": []
    },
    {
      "id": "c-dock",
      "zone": "stack",
      "layer": 4,
      "at": [10, 0],
      "group": "compositor",
      "status": "planned",
      "ghost": true,
      "title": "Dock mode (desk)",
      "summary": "Future goal: external monitor + keyboard/mouse. The groundwork (pinning, desk_ok apps, keyboard hooks) is done; `phonectl mode desk` isn't yet.",
      "details": ["The OnePlus 6 has no video out over USB-C; wayvnc stands in for now."],
      "files": [],
      "adrs": ["0005"]
    },
    {
      "id": "u-status",
      "zone": "stack",
      "layer": 5,
      "at": [-10, -3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "Status bar",
      "summary": "Top bar as high as the camera notch: clock to the left of the camera, Wi-Fi and battery to the right. A tap opens quick settings.",
      "details": [
        "Part of bars.py (GTK 3 + gtk-layer-shell, overlay layer). State from `phonectl bar status --json` every 10 s; nothing at all while the screen is off.",
        "An orange dot while any microphone is open (ALSA's capture status files, every 2 s; ADR 0026)."
      ],
      "files": ["image/overlay/usr/share/lpl/bars.py"],
      "adrs": ["0017"]
    },
    {
      "id": "u-term",
      "zone": "stack",
      "layer": 5,
      "at": [-5, -3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "Main terminal: foot + tmux",
      "summary": "The main interface: a full-screen foot terminal running the tmux session `main`. Apps open as tmux windows.",
      "details": [
        "◀ ▶ switch tmux windows; ⌂ goes back to the shell window, and starts a new terminal if the last one was closed (never before the lock holds).",
        "`phonectl font bigger|smaller|set N`: the font size, kept in the user layer; the terminal gets a generated foot config (system, then the user's foot.ini, then the size).",
        "The main terminal takes the keyboard focus whenever it is shown."
      ],
      "files": ["image/overlay/etc/tmux.conf", "image/overlay/etc/xdg/foot/foot.ini"],
      "adrs": ["0003"]
    },
    {
      "id": "u-browser",
      "zone": "stack",
      "layer": 5,
      "at": [0, -3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "Browser overlay (Firefox ESR)",
      "summary": "Firefox on its own sway workspace (`web`), filling the space between the bars. ⊕ and the launcher's browser entry show it.",
      "details": [
        "Own profile and tuned prefs (1 content process; site isolation per device).",
        "browser_preload=yes starts it hidden so ⊕ is instant (costs ~400-500 MB); once the user closes it, it stays closed until ⊕ or the next session. `browser window` tiles it next to the terminal."
      ],
      "files": [
        "image/overlay/etc/firefox-esr/lpl.js",
        "image/overlay/usr/share/lpl/browser/userChrome.css"
      ],
      "adrs": ["0010", "0017"]
    },
    {
      "id": "u-launcher",
      "zone": "stack",
      "layer": 5,
      "at": [5, -3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "App launcher & manifests",
      "summary": "One TOML file per app. ☰ opens a popup with finger-sized boxes, one tap opens; `tui` apps open as tmux windows, `gui` apps as sway windows.",
      "details": [
        "Built-in: shell (bash), edit (nano), files (mc), top (htop), browser. User apps: ~/.config/lpl/apps/.",
        "`instances = \"single\"` (default) goes to the app's window if it runs; `\"multi\"` (shell) opens a new one each time. ⌂ is `app open shell --focus` (session 41, VM-tested)."
      ],
      "files": ["image/overlay/usr/share/lpl/apps/"],
      "adrs": ["0003"]
    },
    {
      "id": "u-mako",
      "zone": "stack",
      "layer": 5,
      "at": [10, -3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "Notifications (mako)",
      "summary": "`phonectl notify TITLE [BODY]` over D-Bus (busctl); shown top-center on the built-in screen, tap to dismiss.",
      "details": ["The modem's notices stay until tapped."],
      "files": ["image/overlay/etc/lpl/mako/config"],
      "adrs": []
    },
    {
      "id": "u-nav",
      "zone": "stack",
      "layer": 5,
      "at": [-10, 3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "Nav bar",
      "summary": "Bottom bar: ◀ prev · ☰ apps · ⌂ home · ⊕ browser · ⌨ keyboard · ▶ next. Every button just runs a phonectl verb.",
      "details": [
        "Flashes on every press; ⊕ shows moving dots while the browser starts. Waits for the lock like the terminal."
      ],
      "files": ["image/overlay/usr/share/lpl/bars.py"],
      "adrs": ["0017"]
    },
    {
      "id": "u-osk",
      "zone": "stack",
      "layer": 5,
      "at": [-5, 3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "On-screen keyboard (wvkbd)",
      "summary": "wvkbd-mobintl, started hidden, opened by ⌨ above the nav bar; hidden automatically while a hardware keyboard is plugged in.",
      "details": [
        "Layout fullwide + special: `-` and `=` on the first layer.",
        "Starting it hidden fixed a sway 1.10 crash (use-after-free on a layer-shell popup)."
      ],
      "files": ["image/overlay/usr/share/lpl/kbd.sh", "docs/notes/sway-layer-shell-crash.md"],
      "adrs": []
    },
    {
      "id": "u-vnc",
      "zone": "stack",
      "layer": 5,
      "at": [0, 3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "Remote screen (wayvnc)",
      "summary": "`phonectl vnc on`: the screen over VNC, bound to 127.0.0.1 only and reached through an SSH tunnel. Dev images only.",
      "details": [
        "Locking stops VNC (unless vnc_while_locked=yes); VNC keys behind the lock reach only the PIN pad."
      ],
      "files": ["image/overlay/usr/share/lpl/wayvnc.config", "tests/vnc-type.py"],
      "adrs": ["0015"]
    },
    {
      "id": "u-qs",
      "zone": "stack",
      "layer": 5,
      "at": [5, 3.8],
      "group": "ui",
      "status": "on-phone",
      "title": "Quick settings panel",
      "summary": "Tap the status bar: brightness and volume sliders, Wi-Fi, Bluetooth, mobile data and Sleep toggles, keyboard, lock, suspend, restart, power off. Every control is a phonectl verb.",
      "details": [
        "quick.py runs inside the bars process (bars.py imports it): as a process of its own it lagged ~0.7 s on the phone (ADR 0017 addition).",
        "`phonectl quick show|hide|toggle|status` reach it over a socket in $XDG_RUNTIME_DIR. Every lock closes it.",
        "The mobile data tile (off, connecting, on, or why it is off; hidden without a modem) is VM-tested only.",
        "Sleep tile (`phonectl sleep`): suspend when locked on or off for the user (session 41, VM-tested). Tiles are laid out four to a row."
      ],
      "files": ["image/overlay/usr/share/lpl/quick.py", "docs/specs/quick-settings.md"],
      "adrs": ["0017", "0021", "0023"]
    },
    {
      "id": "u-ptt",
      "zone": "stack",
      "layer": 5,
      "at": [10, 3.8],
      "group": "ui",
      "status": "planned",
      "ghost": true,
      "title": "Push-to-talk voice",
      "summary": "Proposed spec: hold to talk, release, and the phone acts on what you said. Speech-to-text runs on the phone; never while locked.",
      "details": [],
      "files": ["docs/specs/push-to-talk.md"],
      "adrs": []
    },
    {
      "id": "u-gest",
      "zone": "stack",
      "layer": 5,
      "at": [-10, 0],
      "group": "ui",
      "status": "planned",
      "ghost": true,
      "title": "Edge gestures (lisgd)",
      "summary": "lisgd is installed but not wired up yet. It needs its own way to read the touchscreen once `phone` leaves the input group.",
      "details": [],
      "files": [],
      "adrs": ["0020"]
    },
    {
      "id": "l-repo",
      "zone": "stack",
      "layer": 6,
      "at": [-6, -3.8],
      "w": 5,
      "group": "user",
      "status": "on-phone",
      "title": "~/.config/lpl (git)",
      "summary": "Everything personal: apps, hooks, sway.d, device.conf overrides, packages.txt, scripts in bin/. It's a git repo: every agent change is a commit.",
      "details": [
        "Created by `phonectl user init` at every session start (only what's missing).",
        "Files with secret-looking names or contents are kept out of git (a filter, not a guarantee)."
      ],
      "files": ["image/overlay/usr/local/bin/phonectl"],
      "adrs": ["0020"]
    },
    {
      "id": "l-bin",
      "zone": "stack",
      "layer": 6,
      "at": [5, -3.8],
      "group": "user",
      "status": "on-phone",
      "title": "~/.local/bin",
      "summary": "User scripts on PATH (after the system's commands). The real files live in ~/.config/lpl/bin/ so they're versioned.",
      "details": [],
      "files": ["image/overlay/usr/share/lpl/session.sh"],
      "adrs": ["0020"]
    },
    {
      "id": "l-export",
      "zone": "stack",
      "layer": 6,
      "at": [10, -3.8],
      "group": "user",
      "status": "on-phone",
      "title": "user export / import",
      "summary": "One archive with the user layer and the list of extra packages, so a reflash keeps your setup. Secrets are excluded by default.",
      "details": [
        "Used across the 2026-11-30 flash: export before, import after.",
        "Also in `make test`: export → wipe → import brings an app back."
      ],
      "files": ["image/overlay/usr/local/bin/phonectl"],
      "adrs": ["0020"]
    },
    {
      "id": "l-manual",
      "zone": "stack",
      "layer": 6,
      "at": [-10, 3.8],
      "group": "user",
      "status": "on-phone",
      "title": "Agent manual",
      "summary": "/usr/share/lpl/agents/AGENTS.md: what the phone is and what an agent may change. ~/AGENTS.md and ~/CLAUDE.md point to it.",
      "details": [
        "Rules: user layer first; sudo only after asking; never touch lock, SSH, network security or mobile data unasked; read SMS only when asked."
      ],
      "files": [
        "image/overlay/usr/share/lpl/agents/AGENTS.md",
        "image/overlay/usr/share/lpl/agents/dev-setup.md",
        "image/overlay/etc/skel/AGENTS.md"
      ],
      "adrs": ["0020"]
    },
    {
      "id": "l-agent",
      "zone": "stack",
      "layer": 6,
      "at": [-4, 3.8],
      "kind": "person",
      "group": "people",
      "status": "planned",
      "title": "Agent on the phone",
      "summary": "An AI agent working in the phone's terminal or over SSH, as user `phone`. It changes the user layer and commits locally; it has no GitHub token and never pushes.",
      "details": [
        "Next: Claude Code installed and logged in on the phone (the sudo policy it waited for is in place); a separate account before agents run unattended."
      ],
      "files": ["image/overlay/usr/share/lpl/agents/AGENTS.md"],
      "adrs": ["0020"]
    },
    {
      "id": "l-clone",
      "zone": "stack",
      "layer": 6,
      "at": [5, 3.8],
      "group": "user",
      "status": "done",
      "title": "Optional dev clone",
      "summary": "A local clone of the repo on the phone. The agent commits on a branch; the laptop fetches over SSH, reviews and merges.",
      "details": [
        "`make sync-local` / `rollback-local` applies the clone's overlay to the running phone, with a backup."
      ],
      "files": ["image/overlay/usr/share/lpl/agents/dev-setup.md", "Makefile"],
      "adrs": ["0020"]
    },
    {
      "id": "l-claude",
      "zone": "stack",
      "layer": 6,
      "at": [10, 3.8],
      "group": "user",
      "status": "planned",
      "ghost": true,
      "title": "Claude Code on the phone",
      "summary": "Documented, not installed yet. The sudo policy it waited for is in place; recommended: a dedicated credential that can be revoked on its own (to be verified).",
      "details": ["Anthropic's apt repository works on arm64 trixie (checked in QEMU)."],
      "files": ["image/overlay/usr/share/lpl/agents/claude-code.md"],
      "adrs": ["0020"]
    },
    {
      "id": "b-repo",
      "zone": "laptop",
      "at": [-6, -5],
      "w": 5,
      "group": "build",
      "status": "done",
      "title": "Git repo = project memory",
      "summary": "Everything an agent needs to continue lives in git: AGENTS.md (entry point), STATUS.md (handoff), TASKS.md, docs/adr/ (decisions), docs/specs/.",
      "details": [
        "\"If it's not in git, it didn't happen.\" One task per session; STATUS.md updated at the end of each.",
        "Public on GitHub (linuxpocketlab/linux-pocket-lab): a branch and pull request per task, merged only on the owner's \"merge\"."
      ],
      "files": ["AGENTS.md", "STATUS.md", "TASKS.md", "docs/CONTEXT.md", "docs/adr/", "docs/specs/"],
      "adrs": ["0006", "0009", "0011"]
    },
    {
      "id": "b-make",
      "zone": "laptop",
      "at": [0, -5],
      "group": "build",
      "status": "done",
      "title": "Makefile",
      "summary": "All entry points: image, vm, test, ssh, sync, rollback, image-arm64, image-oneplus6, check-oneplus6, clean.",
      "details": [],
      "files": ["Makefile"],
      "adrs": []
    },
    {
      "id": "b-debos",
      "zone": "laptop",
      "at": [6, -5],
      "w": 4.5,
      "group": "build",
      "status": "done",
      "title": "debos (container)",
      "summary": "Builds the images from YAML recipes inside its own small VM. Runs from the pinned upstream container (the host's debos is too old).",
      "details": ["amd64 image ~2 min; arm64 / OnePlus 6 ~8–15 min (emulated)."],
      "files": ["scripts/build-image.sh", "scripts/host-setup.sh"],
      "adrs": ["0008"]
    },
    {
      "id": "b-rootfs",
      "zone": "laptop",
      "at": [-6, 0],
      "w": 5,
      "group": "build",
      "status": "done",
      "title": "rootfs.yaml (shared)",
      "summary": "One root filesystem recipe for every target: packages plus image/overlay/ copied 1:1 onto the system.",
      "details": ["Overlay modes are normalized to 0644/0755: never rely on checkout file modes."],
      "files": ["image/rootfs.yaml", "image/overlay/"],
      "adrs": ["0001"]
    },
    {
      "id": "b-recipes",
      "zone": "laptop",
      "at": [0, 0],
      "w": 4.5,
      "group": "build",
      "status": "done",
      "title": "Target recipes",
      "summary": "Thin recipes on top of rootfs.yaml: amd64-vm, arm64-qemu, and the OnePlus 6 device recipe (Mobian repo, device overlay, boot image).",
      "details": [
        "The OnePlus 6 comes in three variants: first-boot (unlocked), locked (own build, no wayvnc) and release (no SSH key, no password, PIN chosen at first start, machine-id made on the first boot; on the OnePlus 6 since 2026-12-06, flashed from CI's release assets).",
        "release.sh runs last in a release build and fails it if a key, a password or wayvnc slipped in; SSH keys only from root's /etc/ssh/authorized_keys/ (phonectl ssh import | pair).",
        "first-boot-id.sh runs last in every build: the machine-id is made on the first boot.",
        "Each image says which one it is: IMAGE_ID, IMAGE_VERSION and BUILD_ID in os-release, `image` in `phonectl status --json`."
      ],
      "files": [
        "image/amd64-vm.yaml",
        "image/arm64-qemu.yaml",
        "image/devices/oneplus-enchilada/oneplus-enchilada.yaml",
        "image/release.sh",
        "image/first-boot-id.sh"
      ],
      "adrs": ["0013", "0015", "0022"]
    },
    {
      "id": "b-out",
      "zone": "laptop",
      "at": [6, 0],
      "w": 4.5,
      "group": "build",
      "status": "done",
      "title": "out/ artifacts",
      "summary": "lpl-amd64.img + kernel/initrd; out/arm64/; out/oneplus6/ boot.img + rootfs.img + package list. Saved known-good phone images.",
      "details": ["out/ is git-ignored; `make clean` removes it."],
      "files": [],
      "adrs": []
    },
    {
      "id": "b-tests",
      "zone": "laptop",
      "at": [-6, 5],
      "w": 5,
      "group": "build",
      "status": "done",
      "title": "Tests",
      "summary": "`make test`: a headless VM boot plus the smoke checks (251 on 2026-12-01) over SSH/QMP, with screenshots. check-oneplus6 checks the phone image without a phone.",
      "details": [
        "Wi-Fi (hwsim), USB gadget and netconsole (dummy_hcd), VNC typing, lock + PIN via real input, export/import, the firewall (network namespace, the sync's trial load), hotplug, quick settings by pointer; sound on the VM's HDA card (PipeWire, volume, the mic dot, browser sound); stand-ins for backlight and Bluetooth; mobile data, SMS and the SIM PIN against a virtual and a mock modem.",
        "Must pass before every push to main.",
        "`make test-release`: the release VM's first start without SSH (screen dumps, keys over QMP, the disk read with debugfs)."
      ],
      "files": [
        "tests/smoke.sh",
        "tests/check-oneplus6.py",
        "tests/wifi-hwsim.sh",
        "tests/usb-gadget.sh",
        "tests/fake-hw.py",
        "tests/qmp.py",
        "tests/release-vm.sh",
        "tests/firewall.sh",
        "tests/modem.sh",
        "tests/netconsole.sh"
      ],
      "adrs": []
    },
    {
      "id": "b-sync",
      "zone": "laptop",
      "at": [0, 5],
      "w": 4.5,
      "group": "build",
      "status": "on-phone",
      "title": "make sync / rollback",
      "summary": "The fast loop: copy image/overlay/ onto a running VM or phone over SSH (with a backup) and reload sway. No image rebuild needed.",
      "details": [
        "Never overwrites the phone's device.conf. Used on the phone over Wi-Fi on 2026-11-29.",
        "Changed firewall rules go in on trial and stay only if a new SSH connection confirms them (VM-tested, not on a phone yet)."
      ],
      "files": ["scripts/sync-overlay.sh", "image/overlay/usr/share/lpl/firewall.py"],
      "adrs": ["0020"]
    },
    {
      "id": "b-flash",
      "zone": "laptop",
      "at": [6, 5],
      "w": 4.5,
      "group": "build",
      "status": "on-phone",
      "title": "Flashing (fastboot)",
      "summary": "Runbook: run the arm64 CI workflow first and flash only an image CI built and checked: its release assets, downloaded with gh and checked against both checksum lists; then `fastboot flash boot` and `flash userdata`. A local build needs the owner's OK each time.",
      "details": [
        "Before a flash: `phonectl user export` and a private copy of the home folder; after: Wi-Fi, then `user import`.",
        "After a release image: the owner's first start on the phone (PIN, admin password), then an SSH key with `phonectl ssh import` or `pair`."
      ],
      "files": ["docs/flashing-oneplus6.md", "docs/first-boot-checklist.md"],
      "adrs": []
    },
    {
      "id": "ci-main",
      "zone": "ci",
      "at": [-3.2, 0],
      "w": 5,
      "group": "ci",
      "status": "done",
      "title": "ci.yml",
      "summary": "On every push/PR to main: builds the amd64 image with KVM and runs `make test` (~4 min). Skips docs-only pushes; on a docs-only PR the `ci` job only runs check.py and is green in seconds (scripts/ci-scope.sh; required checks `ci` and `dco`).",
      "details": [
        "Safe for pull requests from forks: no secrets, read-only token not kept in the checkout, never pull_request_target.",
        "dco.yml: every commit of a pull request needs a Signed-off-by line (ADR 0006)."
      ],
      "files": [".github/workflows/ci.yml", ".github/workflows/dco.yml", "scripts/ci-scope.sh"],
      "adrs": []
    },
    {
      "id": "ci-arm",
      "zone": "ci",
      "at": [3.2, 0],
      "w": 5,
      "group": "ci",
      "status": "done",
      "title": "arm64.yml",
      "summary": "Weekly (Mondays) and by hand before flashing: the arm64 QEMU test plus the OnePlus 6 image build and check. Manual runs attach the checked release image to a pre-release.",
      "details": [
        "Manual runs also build and check the first-boot image (a local build is what gets flashed of it: CI's has a throwaway key).",
        "Release assets: `scripts/release-assets.sh` puts boot.img, the rootfs as zstd (split over 2 GiB), the package list and SHA256SUMS on a pre-release oneplus6-release-<commit>-run<id>, published only once every file is up. Only this job's last step gets a token that can write."
      ],
      "files": [".github/workflows/arm64.yml", "scripts/release-assets.sh"],
      "adrs": ["0022"]
    },
    {
      "id": "p-owner",
      "zone": "team",
      "at": [-5.5, 0],
      "kind": "person",
      "group": "people",
      "status": "done",
      "title": "Owner (human)",
      "summary": "Sets priorities, accepts ADRs, reviews merges, and does the hands-on steps on the real phone (flashing, PIN, checks).",
      "details": ["A human reviews every change (ADR 0006)."],
      "files": ["AGENTS.md"],
      "adrs": ["0006"]
    },
    {
      "id": "p-planner",
      "zone": "team",
      "at": [0, 0],
      "kind": "person",
      "group": "people",
      "status": "done",
      "title": "Planning chat",
      "summary": "Claude without a shell: research, decisions, ADR drafts, specs and task prompts. Its edits are left uncommitted for the builder to review.",
      "details": [],
      "files": ["AGENTS.md"],
      "adrs": []
    },
    {
      "id": "p-builder",
      "zone": "team",
      "at": [5.5, 0],
      "kind": "person",
      "group": "people",
      "status": "done",
      "title": "Builder agent",
      "summary": "Claude Code on the laptop: the only writer. It codes, builds, tests, commits and pushes, one task per session, and updates STATUS.md at the end.",
      "details": ["Stages explicit paths (never `git add -A`)."],
      "files": ["AGENTS.md", "STATUS.md"],
      "adrs": []
    },
    {
      "id": "x-firewall",
      "zone": "stack",
      "layer": 3,
      "at": [-5, 0],
      "group": "security",
      "status": "on-phone",
      "title": "Firewall (nftables)",
      "summary": "Inbound denied by default in every image: one nftables table, loaded at boot, no daemon. On the phone since the flash of session 34.",
      "details": [
        "SSH on USB, Wi-Fi and wired links only; key pairing and the DHCP server on USB only; ping and DHCP replies; nothing else, mobile data links included. No forwarding; outbound open.",
        "`phonectl firewall status`: as `phone` from a record written after each load (only root can ask the kernel).",
        "On a running phone, `make sync` loads changed rules on trial: a timer undoes them after 60 s unless a new SSH connection confirms."
      ],
      "files": [
        "image/overlay/etc/nftables.conf",
        "image/overlay/usr/share/lpl/firewall.py",
        "image/overlay/etc/systemd/system/nftables.service.d/lpl.conf",
        "tests/firewall.sh"
      ],
      "adrs": ["0024"]
    },
    {
      "id": "s-modem",
      "zone": "stack",
      "layer": 2,
      "at": [-5, 0],
      "group": "system",
      "status": "on-phone",
      "title": "Mobile data and SMS (ModemManager)",
      "summary": "Data on demand (off after every boot), receive-only SMS and the SIM PIN, through ModemManager and one root helper. On the phone with a SIM since session 34 (LTE, IPv4 + IPv6); the SIM PIN only against a mock modem so far.",
      "details": [
        "`phone` only reads ModemManager over D-Bus (SMS included); other users get nothing. Changes (data, roaming, APN, delete an SMS, one PIN attempt, never the last one) go through modem.py: one sudo rule, fixed arguments, the PIN on stdin.",
        "lpl-mobile-data.service runs only while data is on: connect, address, route (metric 2048: Wi-Fi and wired links win), MTU, DNS; on a drop it reconnects after 5, 15, 30, 60 s, then every 2 min, until back or data off (session 40, on the phone with a forced drop).",
        "Never without the firewall: the helper asks the kernel, and stopping nftables stops data first.",
        "lpl-modem-enable enables the modem at boot (not needed after a resume) and sets the SIM as SMS storage; received SMS end up in the user's store (the watcher).",
        "No voice calls, no sending of SMS."
      ],
      "files": [
        "image/overlay/usr/share/lpl/modem.py",
        "image/overlay/etc/systemd/system/lpl-mobile-data.service",
        "image/overlay/etc/systemd/system/lpl-modem-enable.service",
        "image/overlay/etc/dbus-1/system.d/lpl-modemmanager.conf",
        "image/devices/oneplus-enchilada/overlay/etc/systemd/system/qcom-modem-setup.service.d/lpl.conf",
        "tests/modem.sh",
        "tests/fake-modem.py"
      ],
      "adrs": ["0004", "0023"]
    },
    {
      "id": "x-polkit",
      "zone": "stack",
      "layer": 3,
      "at": [5, 0],
      "group": "security",
      "status": "on-phone",
      "title": "polkit (grants nothing)",
      "summary": "polkitd is there only because ModemManager refuses everyone without it. One rule says no to everyone but root; rights for `phone` still come from sudo rules alone.",
      "details": [
        "00-lpl.rules sorts before any package's rules; systemd-networkd's own rule keeps working.",
        "Its password helper `polkit-agent-helper-1` has no setuid bit (dpkg-statoverride, all images).",
        "Refuses `phone`'s active session on the phone too (session 34: `pkcheck`, `mmcli`)."
      ],
      "files": ["image/overlay/etc/polkit-1/rules.d/00-lpl.rules"],
      "adrs": ["0021", "0023"]
    },
    {
      "id": "c-sms",
      "zone": "stack",
      "layer": 4,
      "at": [0, 3.8],
      "group": "compositor",
      "status": "on-phone",
      "title": "SMS and SIM watcher",
      "summary": "`phonectl sms watch`, one per session as `phone`: saves each received SMS in `~/.local/share/lpl/sms/` (0700, a JSON file per message), has the helper delete the modem's copy, then the notification \"New SMS\" (never sender or text) and the `on-sms` hook with the store's ID; \"SIM locked\" when the SIM wants its PIN.",
      "details": [
        "The phone's modem keeps ordinary SMS in memory only, so the store is what survives a restart (session 35). `sms list|read|delete` work on it; delete needs no root; `user export` leaves it out.",
        "Remembers what it saved by a hash of the message, so a copy left on the modem is never saved twice. Its first run saves what is on the SIM or modem: one notification \"N stored SMS\", no hooks.",
        "A long message counts once all its parts are there. The store works on the phone (session 35: a normal and a long SMS, kept across a restart)."
      ],
      "files": ["image/overlay/usr/local/bin/phonectl", "tests/modem.sh", "tests/fake-modem.py"],
      "adrs": ["0023"]
    }
  ],
  "edges": [
    ["b-repo", "b-make", "make image / test", "build"],
    ["b-rootfs", "b-recipes", "shared sub-recipe", "build"],
    ["b-recipes", "b-debos", "recipes", "build"],
    ["b-make", "b-debos", "runs", "build"],
    ["b-debos", "b-out", "writes images", "build"],
    ["b-out", "hw-vm", "boot (KVM)", "deploy"],
    ["b-out", "hw-arm64", "boot (emulated)", "deploy"],
    ["b-flash", "hw-op6", "fastboot flash boot + userdata", "deploy"],
    ["b-out", "b-flash", "boot.img + rootfs.img", "build"],
    ["b-tests", "hw-vm", "SSH + QMP smoke checks", "build"],
    ["b-tests", "b-out", "check-oneplus6", "build"],
    ["b-sync", "hw-op6", "make sync TARGET=phone (SSH)", "deploy"],
    ["b-sync", "hw-vm", "make sync", "deploy"],
    ["ci-main", "b-make", "image + test on push", "build"],
    ["ci-arm", "b-recipes", "arm64 + OnePlus 6 builds", "build"],
    ["p-owner", "p-planner", "priorities", "workflow"],
    ["p-planner", "b-repo", "ADR drafts, specs, prompts", "workflow"],
    ["p-owner", "b-repo", "accepts ADRs, reviews", "workflow"],
    ["p-builder", "b-repo", "commits & pushes", "workflow"],
    ["p-builder", "b-tests", "make test before push", "workflow"],
    ["l-clone", "b-repo", "laptop fetches over SSH, reviews, merges", "workflow"],
    ["l-agent", "l-repo", "commits changes", "workflow"],
    ["l-agent", "l-clone", "commits on a branch", "workflow"],
    ["l-manual", "l-agent", "reads first", "workflow"],
    ["hw-op6", "k-bootimg", "boots", "runtime"],
    ["k-bootimg", "k-mobian", "contains", "runtime"],
    ["k-bootimg", "k-initramfs", "contains", "runtime"],
    ["hw-vm", "k-debian", "direct kernel boot", "runtime"],
    ["hw-arm64", "k-debian", "direct kernel boot", "runtime"],
    ["k-juicer", "s-qcom", "firmware from Android partitions", "runtime"],
    ["s-pins", "k-mobian", "pins version", "runtime"],
    ["s-qcom", "s-wifi", "Wi-Fi firmware on the DSP", "runtime"],
    ["s-usb", "s-ssh", "10.66.0.1", "runtime"],
    ["k-netconsole", "s-usb", "kernel log over usb0 (UDP 6666)", "runtime"],
    ["s-net", "s-usb", "usb0 link", "runtime"],
    ["x-autologin", "x-session", "login shell", "runtime"],
    ["x-session", "c-sway", "exec sway", "runtime"],
    ["x-session", "l-repo", "phonectl user init", "runtime"],
    ["c-sway", "u-term", "starts", "runtime"],
    ["c-sway", "u-nav", "starts (phonectl bar run)", "runtime"],
    ["c-sway", "u-osk", "starts (kbd.sh)", "runtime"],
    ["c-sway", "u-mako", "starts", "runtime"],
    ["c-sway", "c-watch", "starts", "runtime"],
    ["x-lockstart", "u-term", "terminal waits for the lock", "runtime"],
    ["x-lockstart", "x-lock", "locks once per sway", "runtime"],
    ["x-lock", "x-pam", "checks PIN", "runtime"],
    ["s-power", "x-lock", "lock before suspend", "runtime"],
    ["c-watch", "c-hooks", "fires", "runtime"],
    ["c-watch", "u-osk", "hides with a hardware keyboard", "runtime"],
    ["c-output", "u-nav", "pins to built-in screen", "runtime"],
    ["u-status", "u-nav", "one process (bars.py)", "runtime"],
    ["l-repo", "c-sway", "sway.d includes", "runtime"],
    ["l-repo", "u-launcher", "user apps", "runtime"],
    ["l-repo", "c-hooks", "user hooks", "runtime"],
    ["l-repo", "x-devconf", "allowed overrides", "runtime"],
    ["l-export", "l-repo", "archive / restore", "runtime"],
    ["u-nav", "phonectl", "every button = a verb", "control"],
    ["c-sway", "phonectl", "key bindings, power key", "control"],
    ["phonectl", "s-wifi", "wifi (D-Bus)", "control"],
    ["phonectl", "x-lock", "lock", "control"],
    ["phonectl", "x-sudo", "timezone, suspend, restart, power off (allowlisted)", "control"],
    ["phonectl", "c-output", "display", "control"],
    ["phonectl", "u-browser", "browser", "control"],
    ["phonectl", "u-launcher", "app", "control"],
    ["phonectl", "u-mako", "notify (busctl)", "control"],
    ["phonectl", "u-vnc", "vnc", "control"],
    ["phonectl", "u-term", "win, term, font", "control"],
    ["x-devconf", "phonectl", "read at start", "control"],
    ["phonectl", "l-export", "user export|import", "control"],
    ["l-agent", "phonectl", "scripts the phone", "control"],
    ["u-status", "u-qs", "a tap opens it (same process)", "runtime"],
    ["u-qs", "phonectl", "every control = a verb", "control"],
    ["phonectl", "s-bt", "bt (rfkill)", "control"],
    ["phonectl", "s-backlight", "brightness (logind)", "control"],
    ["phonectl", "s-audio", "volume (wpctl)", "control"],
    ["u-browser", "s-audio", "sound (PulseAudio socket)", "runtime"],
    ["u-status", "s-audio", "mic-in-use dot (ALSA status)", "runtime"],
    ["phonectl", "s-power", "suspend, power restart|off", "control"],
    ["x-lock", "u-qs", "every lock closes it", "runtime"],
    ["phonectl", "x-firewall", "firewall status", "control"],
    ["x-firewall", "s-ssh", "inbound: USB, Wi-Fi, wired only", "runtime"],
    ["s-modem", "x-firewall", "no data without it", "runtime"],
    ["phonectl", "s-modem", "modem status, SMS; changes via the root helper", "control"],
    ["x-polkit", "s-modem", "root only", "runtime"],
    ["x-sudo", "s-modem", "modem.py", "control"],
    ["s-modem", "s-net", "DNS (resolvectl)", "runtime"],
    ["c-sway", "c-sms", "starts", "runtime"],
    ["s-modem", "c-sms", "new SMS, SIM lock (read only)", "runtime"],
    ["c-sms", "c-hooks", "on-sms ID", "runtime"],
    ["c-sms", "u-mako", "New SMS, SIM locked", "runtime"]
  ],
  "views": {
    "overview": {"label": "Overview", "pos": [10, 38, 70], "target": [-14, 8, 0]},
    "stack": {"label": "Phone stack", "pos": [26, 16, 30], "target": [0, 9.5, 0]},
    "ui": {"label": "Top: UI & user", "pos": [6, 34, 24], "target": [0, 17, 0]},
    "build": {"label": "Build & deploy", "pos": [-14, 22, 30], "target": [-28, 8, 0]},
    "workflow": {"label": "People & workflow", "pos": [-6, 30, 36], "target": [-24, 13, 6]}
  }
};
