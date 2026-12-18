# Counter — Hermes Agent client for HarmonyOS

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
- Product name: **Counter**; HarmonyOS bundle `com.fourleven.counter`
- License: **GPL-3.0-only** (our changes too). Keep `LICENSE`, `NOTICE`,
  `THIRD_PARTY_NOTICES.md` and `LICENSES/` with any distribution; the **Counter
  name and reply-ring mark are not covered** — see [`TRADEMARK.md`](TRADEMARK.md)
- Not an official Hermes / hermes-console product; no affiliation with upstream

## Star it · help us find test devices

If Counter is useful to you, please give it a **Star** (top right ⭐) — that is
the most direct way to help more Hermes + HarmonyOS users find it.

We may publish **test builds** later (for example for connecting to other,
heterogeneous agent instances beyond Hermes, and running Hermes locally on the
phone, which are still in progress) and will be looking for more **HarmonyOS
phones** to try them on. A
chat group or contact details may be added here later; until then, **Watch**
this repo or open an issue with your phone model and HarmonyOS version if you
can help test new builds.

## Features

- Connect to your own Hermes instance: Hermes Dashboard REST + WebSocket, an SSH channel, and an in-app tsnet node that joins your Tailscale network without the system VPN
- Sessions and chat, approvals (approve / deny / answer questions)
- Attachments (images, files), system speech recognition, clipboard
- Hermes pages: board, cron jobs, skills, memory, models, ...
- HarmonyOS native: notifications, share, QR scanner, save to device, secure storage
- Home-screen service cards: 2×2 / 2×4 "Status", "Status · New", "New"

## Preview

![Counter screens](docs/images/screens.png)

Real device screenshots (demo profile; status bar edited): Home, Chat, a chat mid-turn, Settings.

![Home-screen service cards](docs/images/cards.png)

Service cards rendered from the app's colours and font scale (rendered image,
not a device screenshot): 2×2 "Status" (needs you / idle), 2×4 "Status · New"
(4 columns × 2 rows, with a "＋ New chat" chip), 2×2 "New".

## Install and use

Not on AppGallery; install it yourself:

1. Get the unsigned HAP from [Releases](../../releases); if Releases is empty, build it from source (below).
2. Sign it with your own certificate and install it (DevEco Studio automatic signing, or the SDK signing tool + `hdc install`).
3. Open Counter, enter your Hermes instance's Dashboard URL (default `http://<host>:9119`), and sign in. You can also use the in-app node (Tailscale login) under Settings → Connection.

## Requirements

- HarmonyOS **5.0.5 (API 17)** or newer, arm64 phone
- A reachable Hermes Agent instance (Dashboard reachable, or SSH / Tailscale)
- Your own signing certificate for the HAP (no signed builds in this repo)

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

## What is here

```
overlay-v2/
  platform/ohos/     our native plugins, permissions, resources, libsqlite3.so, libhermes_tsnet.so
  native/tsnet/      Go source and build script for the tsnet node
  patches/           one patch per concern (why and drop conditions in meta.yaml)
  tools/             apply_overlay.py, bootstrap_ohos.py, branding.py, ...
  BASE               pinned upstream commit
docs/                verification / audit notes, preview images
```

The `ohos/` shell itself is **generated** by the OHOS Flutter toolchain and is
not stored here; the repo only keeps our `overlay-v2/platform/ohos/`.

## Sources and acknowledgements

- **Upstream**: [`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console) **v1.5.0** (GPL-3.0-only) — the application itself, a community client for Hermes Agent; Hermes Agent itself is [`NousResearch/hermes-agent`](https://github.com/NousResearch/hermes-agent).
- Earlier sources inherited by upstream (e.g. `rusty4444/hermes-android`) and third-party libraries / assets are credited in `NOTICE`, `THIRD_PARTY_NOTICES.md`, `LICENSES/` and `ASSET_PROVENANCE.md`.
- No affiliation with Hermes / hermes-console; not an official product.

## What we added on top of upstream

- **HarmonyOS platform layer** (`overlay-v2/platform/ohos/`): native plugins (notifications, share, QR scanner, gallery/camera, save-to-device, secure storage, speech recognition & TTS, recording, audio playback, background keep-alive, Home Widget data bridge, home-screen service cards, document preview, logging, ...), `EntryAbility`, permissions, resources, our own `libsqlite3.so` build.
- **In-app tsnet node** (`overlay-v2/native/tsnet/` + `libhermes_tsnet.so`): a Tailscale userspace node and local proxy inside the phone, so you can reach your instance without the system VPN.
- **Patches** (`overlay-v2/patches/0001–0023`, changes up to 2026-12-18): platform UI branches, reconnect retry, approval compatibility, theme, voice, branding, licences, cn.bing default search, diagnostics, background keep-alive/socket/network, attachment fallback, the post 12-13 batch (connection truth, preloading, privacy page, card data, ...), the 12-18 stuck-notice/error-card fixes (`notification.clear` scope, app-wide notice handles, `assistant_error` dismiss), and the same day's attachment-cache timestamp, release crash surface, hook-block / long-prompt folding, route-picker/radius polish and numeric preference reads.
- **Brand**: the Counter name, the "reply ring" icon (two dialogue arcs and a dot) and matching copy; app icon, splash and about page are ours.
- **Chinese copy and terminology**, switching in-app search to cn.bing.com and similar localisation work.
- Our changes are released under **GPL-3.0-only** as well.

## Roadmap

Keep what we have solid (bug fixes, following upstream releases); maybe later on, try running Hermes directly on the phone (still researching, not started).

## Feedback and contributions

This is a **personal side project by an individual developer** with limited
capacity; **no guarantee it is bug-free**. Issues and pull requests are welcome.

## Licence

Code: **GPL-3.0-only** (`LICENSE`). Names and marks: see [`TRADEMARK.md`](TRADEMARK.md).

## Security

No credentials, keystores or signing passwords belong in this repository.
`local.properties`, build output, `.dart_tool/`, `*.hap`, `*.p12`, `*.jks` and
similar files are ignored. Please open an issue if you find a leaked secret or
a security problem.
