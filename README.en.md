# Counter — a HarmonyOS client for Hermes Agent

**English** | [中文](README.md)

[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue.svg)](LICENSE)
[![Base: hermes-console v1.5.0](https://img.shields.io/badge/base-hermes--console%20v1.5.0-lightgrey.svg)](https://github.com/xP3ta/hermes-console)
[![Platform: HarmonyOS](https://img.shields.io/badge/platform-HarmonyOS%20(ArkTS%20%2B%20Flutter)-3ddc84.svg)](#)

![Counter](docs/images/hero.png)

Counter is a **HarmonyOS** phone client for your own **Hermes Agent** gateway: chat, approvals, notifications, rooms, scheduled tasks and files in your pocket. Your data stays between your phone and your own server.

> The current product is Hermes-first. General multi-agent support, cross-agent workspaces and permission leases are future ideas, not current features.

## Features

- **Three connection modes**: direct Hermes Dashboard, SSH, or an in-app Tailscale node (no system-wide VPN).
- **Clean transcript**: only your prompt and the agent's reply stay in the body; persona, skill, memory and plugin context fold into expandable chips; long prompts fold at ten lines.
- **Clear run states**: six tool-call states, unified error/interruption notices, a persistent refused-send line, neutral declined/cancelled states; steer and cross-agent messages stay out of the main text.
- **Hermes features**: sessions, attachments, approvals and questions, Kanban, cron, skills, memory, models and bot profiles.
- **Rooms**: a room can span Hermes instances; opening the list reads rooms from other saved connections, tapping a remote room switches to its host and opens it, and an offline host keeps its last cache.
- **HarmonyOS native**: notifications, share, scan, save to phone, secure storage and home widgets.
- **Update check**: checks GitHub Releases on launch and links to a newer build.

## Preview

![Counter screens](docs/images/screens.png)

Home, chat, a working chat and settings (real device, demo profile).

![Home widgets](docs/images/cards.png)

Home widgets: 2×2 Status, 2×4 Status · Create, 2×2 Create.

## Install

1. Download the unsigned HAP from [Releases](https://github.com/Fourleven/counter/releases).
2. Sign it with your own certificate: DevEco Studio automatic signing, or `hap-sign-tool` + `hdc install`.
3. Open Counter, enter your Hermes Dashboard address, or connect via SSH / the in-app Tailscale node.

- Bundle: `com.fourleven.counter`
- Current version: `1.1.0 / build 1`
- Requires HarmonyOS 5.0.5 (API 17)+ on arm64, and a reachable Hermes Agent.

## Build from source

Requires the Flutter OHOS toolchain (3.47.9 / Dart 3.13.7) and the HarmonyOS command-line SDK:

```sh
flutter pub get
flutter analyze --no-pub
flutter build hap --release --no-codesign
```

The artifact is `build/ohos/hap/entry-default-unsigned.hap`.

## Licence and origin

Counter is a modified version of [Hermes Console](https://github.com/xP3ta/hermes-console) v1.5.0, Copyright (c) 2026 XPeta Lab, released under **GPL-3.0-only**. Counter is an independent derivative and is not affiliated with or endorsed by Nous Research or the Hermes Agent maintainers.

Keep `LICENSE`, `NOTICE`, `THIRD_PARTY_NOTICES.md` and `MODIFICATIONS.md`; the Counter name and reply-ring mark are not covered by GPL — see [`TRADEMARK.md`](TRADEMARK.md) and [`docs/PRIVACY.md`](docs/PRIVACY.md).
