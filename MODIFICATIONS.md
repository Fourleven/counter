# Modifications

Counter is a modified version of [Hermes Console](https://github.com/xP3ta/hermes-console) v1.5.0 (commit 4fb32bc), Copyright (c) 2026 XPeta Lab, licensed under GPL-3.0-only.

Changes made by Fourleven Studio, 2026-12:
- Added HarmonyOS platform shell and native plugins (`ohos/`).
- Added application-internal tailnet node (tsnet) connection method and related routing.
- Replaced upstream branding and artwork (Oct 2026-Dec 2026) with original Counter branding:
  - New Counter mark: two unequal dialogue arcs around an accent dot.
  - New launcher, about, splash and notification icons.
- Updated product name to Counter, application id `com.fourleven.counter`, vendor `Fourleven Studio`.
- Removed upstream personal endpoints, links and release targets from the app and documentation where applicable.
- Added connection truth, stability and diagnostic improvements.
- Added hosted-room cross-instance cache, RoomLink diagnostics and bot/connection labels; host gateway remains the room authority.
- Added shared agent-contract groundwork (`AgentMember`, roles, `AgentWorkspace`, `AgentTask`, `PermissionMode`); not a general multi-agent adapter yet.
- Replaced the overlay-only repository with the complete upstream v1.5.0 source baseline; removed the Android shell and Android-only tooling; repository docs are build/release documentation only.

All modifications are released under GPL-3.0-only. The original copyright and license notices remain in `LICENSE`, `NOTICE`, and `THIRD_PARTY_NOTICES.md`.
