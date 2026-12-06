# 0004 — Connectivity scope: Wi-Fi, then data + SMS; no voice calls

- Status: accepted
- Date: 2026-11-14

**Context:** Call audio on mainline Qualcomm still needs out-of-tree patches; VoLTE is
experimental; many countries have switched 3G off already, and 2G goes next.

**Decision:** Wi-Fi first (iwd). Later mobile data + SMS via ModemManager (`phonectl data`,
`phonectl sms`, an `on-sms` hook, e.g. for 2FA codes). Voice calls are out of scope.

**Consequences:** Much simpler hardware milestone. The device can't call emergency numbers —
state this clearly in the README before any public release. Test SMS on 4G per carrier.
- 2026-12-01: details decided in ADR 0023 (receive-only SMS, data on demand, polkitd that
  grants nothing, one root helper) and ADR 0024 (firewall before mobile data).
