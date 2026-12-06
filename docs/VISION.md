# Vision

_A minimal, stable and secure Linux for phones: a foundation for software your agents
build on demand._

## 1. A small, solid foundation for an agentic world

Most phone software assumes a person tapping through apps. Linux Pocket Lab assumes that
more and more of the work will be done by AI agents acting for you, and that this needs
a different kind of base: small enough to understand completely, stable enough to build
on, and secure enough to let an agent work on it.

So the foundation is deliberately minimal. Debian underneath, a terminal as the home
screen, a browser when you need the web, mobile data, Wi-Fi, a lock screen and a day on
battery. Every behaviour goes through one command, `phonectl`, which reports its state as
JSON. Apps are one small file each, hooks are scripts, and all configuration is text in
git. The security model is built for agents from the start:

- a firewall that denies by default;
- SSH keys only;
- no keys or default passwords in release images;
- private data like received SMS kept out of logs and exports;
- agents that can't get past the lock or root.

The foundation changes slowly and carefully. Everything else is meant to change fast.

## 2. Software on demand, and software you can throw away

The cost of writing software has collapsed. When an agent can write a working tool in
minutes, the old model of searching an app store, installing someone else's idea of what
you need and keeping it forever stops making sense. Software can be written for one
person, for one purpose, when it's needed, and thrown away or rewritten when it isn't.

Linux Pocket Lab wants to explore what that looks like on a device you carry every day.
You describe what you need, and an agent on the phone builds it in your user layer: a
script, a terminal app, a hook that reacts to an event. The foundation gives it a stable
contract (`phonectl`, manifests, hooks) and a manual to work from. Your layer is yours:
versioned in git, exported and restored across reflashes, and easy to reset. If something
stops being useful, you delete it; the phone underneath doesn't care.

That makes the phone less a product you configure and more a personal workshop: a stable
bench, with tools made to measure on top of it.

## 3. Sharing what people build

If software is cheap to make, the valuable thing to share may not be the code. It may be
the idea, the spec, the prompt, the manifest, a hook that solved a real problem. Over
time, the project wants a place where people share what they and their agents built:
small apps, hooks, recipes and specs others can adopt, adapt or regenerate for their own
needs. Maybe it grows into a real exchange, or a market, for user contributions.

That only works if running someone else's contribution is safe. That's why sandboxing
apps by default and a separate user for agents are on the roadmap: so a shared tool gets
only what it needs, and nothing of yours by accident.

## What it isn't

Not an Android replacement for everyone, not a polished app ecosystem, and no voice
calls. It's a lab, early and on one device, for people who want to find out what a phone
becomes when software is written on demand.
