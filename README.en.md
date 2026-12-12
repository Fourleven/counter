# Counter / Hermes Console — HarmonyOS port

**English** | [中文](README.md)

This repository holds **our HarmonyOS overlay** for
[`xP3ta/hermes-console`](https://github.com/xP3ta/hermes-console), not a
fork of the whole application.

- Base: upstream `hermes-console` **v1.5.0**, commit
  `4fb32bca7a792bc6d7ec5e6192bca7d9b291ea78` (see `overlay-v2/BASE`).
- Product name: **Counter**; HarmonyOS bundle `com.fourleven.hermes_ohos`.
- Upstream license: **GPL-3.0-only**. Keep `LICENSE`, `NOTICE`,
  `THIRD_PARTY_NOTICES.md` and `LICENSES/` with any distribution.

## What is here

```
overlay-v2/
  platform/ohos/     native plugins, permissions, resources, libsqlite3.so
  patches/           one patch per concern, with meta.yaml
  tools/             apply/bootstrap/branding/pubspec helpers
  BASE               pinned upstream commit
docs/                verification and audit notes from the port
```

The `ohos/` shell itself is **generated** by the OHOS Flutter toolchain;
only files we own live in `overlay-v2/platform/ohos/`. This keeps upstream
updates from turning the whole tree into a conflict.

## Build from a clean upstream checkout

Requires the OHOS Flutter toolchain used for this port: **3.47.9** (Dart
3.13.7), and the HarmonyOS command-line SDK. Paths are examples; adjust to
your machine.

```bash
git clone https://github.com/xP3ta/hermes-console.git console-1.5
git -C console-1.5 checkout v1.5.0

python3 overlay-v2/tools/apply_overlay.py ../console-1.5 --build
```

Or, if the `ohos/` shell already exists:

```bash
python3 overlay-v2/tools/apply_overlay.py ../console-1.5 --skip-shell --build
```

The script runs `pub get`, `gen-l10n`, and optionally
`flutter build hap --release --no-codesign`. The unsigned HAP is a build
artifact, not committed here.

## Status

The latest verified source overlay includes the save-to-device URI fix:
`DocumentViewPicker.save()` returns a `file://docs/...` URI, and the target
must stay that URI; converting it to a bare `/storage/...` path loses the
picker grant. See `docs/验证-20261212-1.5-savefix.md`.

The unsigned HAP is on the
[Release](https://github.com/Fourleven/counter/releases/tag/v1.5.0-ohos-savefix),
not in git.

Unsigned HAPs, diagnostic logs, signing material and local SDK paths are
intentionally not stored in git. If a binary is published, attach it to a
GitHub Release and make the matching source overlay/tag available.

## Security

No credentials, keystores or signing passwords belong in this repository.
`local.properties`, build output, `.dart_tool/`, `*.hap`, `*.p12`, `*.jks`
and similar files are ignored. Run a secret scan before making the
repository public.
