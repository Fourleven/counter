# Counter — Hermes Console for HarmonyOS

**English** | [中文](README.md)

Counter is a **HarmonyOS overlay** for
[`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console). Upstream is
the Android / iOS / desktop Hermes client; we add HarmonyOS native plugins,
permissions, resources and build scripts on top of its `v1.5.0` without
forking the whole app.

- Base: upstream `hermes-console` **v1.5.0**, commit
  `4fb32bca7a792bc6d7ec5e6192bca7d9b291ea78` (see `overlay-v2/BASE`)
- Product name: **Counter**; HarmonyOS bundle `com.fourleven.hermes_ohos`
- License: **GPL-3.0-only**. Keep `LICENSE`, `NOTICE`, `THIRD_PARTY_NOTICES.md`
  and `LICENSES/` with any distribution
- Not an official Hermes / hermes-console product; no affiliation with upstream

## What it does

Counter is a phone client for Hermes Agent: connect to your own Hermes
instance (on a PC, server or LAN machine) and use its sessions, approvals,
attachments, boards and cron jobs from the phone, plus HarmonyOS native
pieces such as notifications, share, QR scanning and secure storage.

## What is here

```
overlay-v2/
  platform/ohos/     our native plugins, permissions, resources, libsqlite3.so
  patches/           one patch per concern (why and drop conditions in meta.yaml)
  tools/             apply_overlay.py, bootstrap_ohos.py, branding.py, ...
  BASE               pinned upstream commit
docs/                verification and audit notes from the port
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
