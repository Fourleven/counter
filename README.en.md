# Counter

Counter is a **HarmonyOS** client for your own **Hermes Agent** gateway: chat, sessions, approvals, notifications, rooms, scheduled tasks and files from your phone.

- Three connection modes: direct Dashboard, SSH, and an in-app Tailscale node (no system-wide VPN).
- Chat, files, approvals, cron, notifications, Bots, Rooms and Canvas from Hermes Dashboard.
- Rooms hosted by multiple Hermes instances can appear in one list: this release caches rooms across connections and improves bot names; live aggregation and one-tap remote room opening are still in progress.
- The current product is Hermes-first. General multi-agent support, cross-agent workspaces, permissions and leases are future ideas, not current features.

Chinese: [README.md](README.md)

## Install

Download the unsigned HAP from [Releases](https://github.com/Fourleven/counter/releases) and sign it yourself (DevEco Studio automatic signing, or `hap-sign-tool` + `hdc install`).

- Bundle: `com.fourleven.counter`
- Current version: `1.5.0 / 14074`
- The repository contains build source, configuration and documentation only — no research reports, drafts or internal work logs.

## Build

Requires the Flutter OHOS toolchain and HarmonyOS SDK:

```sh
flutter pub get
flutter analyze --no-pub
flutter build hap --release --no-codesign
```

The artifact is `build/ohos/hap/entry-default-unsigned.hap`.

## Licence and origin

Counter is a modified version of [Hermes Console](https://github.com/xP3ta/hermes-console) v1.5.0, Copyright (c) 2026 XPeta Lab, released under **GPL-3.0-only**. `LICENSE`, `NOTICE`, `THIRD_PARTY_NOTICES.md` and `MODIFICATIONS.md` are retained. Counter is an independent derivative and is not affiliated with or endorsed by Nous Research or the Hermes Agent maintainers.
