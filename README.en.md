# Counter — Hermes Console for HarmonyOS

**English** | [中文](README.md)

[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue.svg)](LICENSE)
[![Base: hermes-console v1.5.0](https://img.shields.io/badge/base-hermes--console%20v1.5.0-lightgrey.svg)](https://github.com/xP3ta/hermes-console)
[![Platform: HarmonyOS](https://img.shields.io/badge/platform-HarmonyOS%20(ArkTS%20%2B%20Flutter)-3ddc84.svg)](#)

![Counter](docs/images/hero.png)

Counter is a **HarmonyOS phone client for Hermes Agent**, built as a
**HarmonyOS overlay** on the community client
[`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console) **v1.5.0**:
upstream is the Android / iOS / desktop Hermes client, and we add HarmonyOS
native plugins, permissions, resources and build scripts on top of it.

- Base: upstream `hermes-console` **v1.5.0**, commit
  `4fb32bca7a792bc6d7ec5e6192bca7d9b291ea78` (see `overlay-v2/BASE`)
- Product name: **Counter**; HarmonyOS bundle `com.fourleven.hermes_ohos`
- License: **GPL-3.0-only** (our changes too). Keep `LICENSE`, `NOTICE`,
  `THIRD_PARTY_NOTICES.md` and `LICENSES/` with any distribution
- Not an official Hermes / hermes-console product; no affiliation with upstream

## Features

- Connect to your own Hermes instance (LAN, private network, Tailscale, ...):
  Hermes Dashboard REST + WebSocket, plus an SSH channel
- Sessions and chat, approvals (approve / deny / answer questions)
- Attachments (images, files), system speech recognition, clipboard
- Hermes pages: board, cron jobs, skills, memory, models, ...
- HarmonyOS native: notifications, share, QR scanner, save to device, secure storage
- Home-screen service cards: 2×2 / 2×4 "Status", "Status · New", "New"

## Preview

![Home-screen service cards](docs/images/cards.png)

Service cards rendered from the app's colours and font scale (rendered image,
not a device screenshot): 2×2 "Status" (needs you / idle), 2×4 "Status · New"
(with a "＋ New chat" chip), 2×2 "New".

## Sources and acknowledgements

- **Upstream**: [`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console) **v1.5.0** (GPL-3.0-only) — the application itself, a community client for Hermes Agent; Hermes Agent itself is [`NousResearch/hermes-agent`](https://github.com/NousResearch/hermes-agent).
- Earlier sources inherited by upstream (e.g. `rusty4444/hermes-android`) and third-party libraries / assets are credited in `NOTICE`, `THIRD_PARTY_NOTICES.md`, `LICENSES/` and `ASSET_PROVENANCE.md`.
- No affiliation with Hermes / hermes-console; not an official product.

## What we added on top of upstream

- **HarmonyOS platform layer** (`overlay-v2/platform/ohos/`): native plugins (notifications, share, QR scanner, gallery/camera, save-to-device, secure storage, speech recognition & TTS, recording, audio playback, background keep-alive, Home Widget data bridge, document preview, logging, ...), `EntryAbility`, permissions, resources, our own `libsqlite3.so` build.
- **Patches** (`overlay-v2/patches/0001–0014`): platform UI branches, reconnect retry, approval compatibility, theme, voice, branding, licences, cn.bing default search, diagnostics, background keep-alive/socket/network, attachment fallback.
- **Done later** (not merged back into this repo snapshot yet; coming with the next update):
  - **built-in tsnet node**: Tailscale node compiled into `libhermes_tsnet.so`, so the phone can connect without the system VPN;
  - **home-screen service cards**: 2×2 / 2×4 "Status", "Status · New", "New" (five forms);
  - the **"reply ring" app icon** and the Counter brand;
  - other fixes from this batch.
- **Chinese copy and terminology**, the "Counter" product name, switching in-app search to cn.bing.com and similar localisation work.
- Our changes are released under **GPL-3.0-only** as well.

## What is here

```
overlay-v2/
  platform/ohos/     our native plugins, permissions, resources, libsqlite3.so
  patches/           one patch per concern (why and drop conditions in meta.yaml)
  tools/             apply_overlay.py, bootstrap_ohos.py, branding.py, ...
  BASE               pinned upstream commit
docs/                verification and audit notes, preview images
```

The `ohos/` shell itself is **generated** by the OHOS Flutter toolchain and is
not stored here; the repo only keeps our `overlay-v2/platform/ohos/`.

## Build from a clean upstream checkout

Requires the OHOS Flutter toolchain used for this port: **3.47.9** (Dart
3.13.7), plus the HarmonyOS command-line SDK. Paths below are examples; the
tool defaults can be overridden with `COUNTER_FLUTTER` and `COUNTER_SDK`.

```bash
git clone https://github.com/xP3ta/hermes-console.git console-1.5
git -C console-1.5 checkout v1.5.0
git clone https://github.com/Fourleven/counter.git counter

python3 counter/overlay-v2/tools/apply_overlay.py console-1.5 --build
```

Use `--skip-shell` when the `ohos/` shell already exists. The script runs
`pub get`, `gen-l10n`, and with `--build` also
`flutter build hap --release --no-codesign`. The unsigned HAP is a build
artifact, not committed here.

## Status (2026-12-17)

- The `overlay-v2` snapshot in this repo is from **2026-12-13** (patches 0001–0014).
- Later device work (built-in tsnet node, home-screen service cards, ...) is
  **not merged back into the overlay yet**; it will land in the next update.
- Binaries only go to GitHub Releases, never into git.

## "Running Hermes locally on the phone" (planned exploration)

Right now Counter is a **client**: everything runs on the Hermes machine you
connect to. Next we want to try running Hermes itself on the phone.

Known so far (researched, no code yet):

- Third-party HarmonyOS apps **cannot fork/exec subprocesses**, so the Android
  route (Termux + proot + Ubuntu) does not carry over, and there is no systemd;
  background apps get frozen by the system.
- Possible paths: embed CPython as a `.so` through ArkTS/NAPI and run the
  Hermes core in-process; or boot a tiny Linux VM inside the app. Neither has
  been verified.
- Even if it works, its ceiling is "a chat client with its own runtime" - it
  cannot replace an always-on machine.
- When work starts it will show up on a branch and in a Release; no timeline
  promised until then.

## Security

No credentials, keystores or signing passwords belong in this repository.
`local.properties`, build output, `.dart_tool/`, `*.hap`, `*.p12`, `*.jks` and
similar files are ignored. Please open an issue if you find a leaked secret or
a security problem.
