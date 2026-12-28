# Counter Ownership / Pruning Map

> 2026-12-28, batch 1 read-only inventory. `keep` = keep; `replace` = needs interface/ownership cleanup; `delete candidate` = needs build/test proof before removing; `hold` = don't touch yet.

## Top-level inventory

| Path | Tracked files | Size (excl. ignored build/node_modules) | Status | Notes |
|---|---:|---:|---|---|
| `lib/` | 1370 | 40M | keep / replace | 1371 Dart files, ~1,009,294 lines including generated l10n; shared app + our modules. Giant files: `chat_screen.dart` 32.7k lines, `active_chat_service.dart` 40.9k lines. |
| `test/` | 2406 | 38M | keep | Existing test suite; don't prune before baseline gates. |
| `ohos/` | 72 | 114M | keep | Current HarmonyOS host + plugins + native libs (`libhermes_tsnet.so`, `libsqlite3.so`). |
| `android/` | 207 | 1.7M | delete candidate | Not target platform. Check dependency first: `pubspec.yaml:173` references `android/app/src/main/res/drawable-nodpi/splash_logo.png`; plugin deps `image_picker_android`, `webview_flutter_android`. |
| `docs/` | 59 | 4.2M | keep / audit | Our docs + release checklist; upstream docs were removed in baseline commit and remain available at tag `upstream-base/1.5.0`. |
| `assets/` | 112 | 8.7M | keep | Branding, fonts, viewers, l10n etc. Prune only with asset reference scan. |
| `shaders/` | 2 | 12K | keep | `live_reply_tail.frag`, `liquid_glass.frag`. |
| `scripts/` | 8 | 32K | audit | Includes `release-gate.sh`; keep used release/build scripts. |
| `specs/` | 10 | 96K | hold | Upstream specs/reference; move or archive only after audit. |
| `sbom/` | 6 | 664K | keep | License/SBOM material; do not drop casually. |
| `tool/` | 94 | 892K | audit | Upstream developer tools; check references before removing. |
| `test_tools/` | 2 | 16K | keep | Test helpers. |
| `server-patches/` | 1 | 4K | delete candidate | Check whether any OhOS build/release flow references it; not used by Flutter app at first look (verify). |
| `LICENSES/` | 9 | 96K | keep | Third-party licenses. |

## Platform checks found (`Platform.*` / `isOhosPlatform`)

33 occurrences in 16 files under `lib/core`:

- **OHOS reuse / active branches**: `services/ohos_image_pick.dart` (defines `isOhosPlatform`), `services/active_chat_service.dart`, `services/webview_proxy.dart`, `screens/chat_screen.dart`, `screens/notification_settings_screen.dart`, `bots/ui/room/room_screen.dart`.
- **Android-specific candidates to audit** (possibly dead/skipped on OHOS): `services/notifications/background_listener.dart` (6), `services/notifications/voice_notification_card_adapter.dart` (3), `shell/mascot_bridge.dart`, `services/platform/native_appearance.dart`, `screens/voice_settings_screen.dart`, `services/voice/tts_engine.dart`, `services/voice/voice_service.dart`, `services/secure_storage.dart`, `services/sealed_local_files.dart`, `models/connection.dart`.

**Rule:** don't delete `Platform.isAndroid` blindly — `notification_settings_screen.dart` uses `Platform.isAndroid || isOhosPlatform` (OHOS intentionally reuses some Android paths).

## Dependency rough scan

Packages in `pubspec.yaml` with no direct `package:` import match in `lib/` (rough scan, **not** proof of unused; federated/overlay/transitive uses possible):

`shared_preferences_ohos`, `path_provider_ohos`, `webview_flutter_ohos`, `video_player_ohos`, `local_auth_ohos`, `cupertino_icons`, `flutter_animate`, `flutter_staggered_animations`, `go_router`, `json_annotation`.

Next step: inspect each against plugin registration, generated code, asset use, and pubspec platform overrides before removing anything.

## Pruning work orders (not executed)

- **Batch 2A — platform shell**: make a branch/tag; first handle `pubspec.yaml:173` asset path and plugin declarations; then remove/archive `android/`; verify analyze/tests/HAP. Check `server-patches/`, `scripts/`, `specs/`, `tool/` references.
- **Batch 2B — dependencies**: verify the rough list above with `flutter pub deps`/import scan; remove only proven unused; lockfile and build after each group.
- **Batch 3 — platform interfaces**: start with connection/network (tsnet/proxy), notifications/background, storage/security; move OS checks behind `lib/core/platform/`; keep OHOS behavior unchanged.
- **Batch 4 — own modules**: keep Counter widgets in `lib/core/widgets/counter/`; future features in `lib/features/`; no rewrite of giant upstream files during pruning.

## Already out of scope for batch 0/1

No source deletion, no feature changes, no version bump, no new HAP build required for this inventory; baseline verification only.

## Batch 2A progress (2026-12-28)

- Moved splash mark asset reference out of Android shell: copied `android/app/src/main/res/drawable-nodpi/splash_logo.png` to `assets/branding/splash_logo.png` (same bytes); updated `pubspec.yaml` and `StartupHandoff.markAsset` (`lib/core/widgets/startup_handoff.dart`). Android source file kept for now so existing Android-resource contract tests remain valid.
- Plugin dependency removal is **blocked until platform abstraction**: `lib/` directly imports `package:image_picker_android/...` in `core/scan/scan_platform.dart`, `core/screens/chat_screen.dart`, `core/services/chat_wallpaper_store.dart`, `core/widgets/ssh_terminal_compose.dart`; and `package:webview_flutter_android/...` in `core/browser/webview_render_guard.dart`, `core/screen/takeover_view.dart`, `core/widgets/artifact_viewer/artifact_html_policy.dart`, `core/widgets/artifact_viewer/web_preview.dart`.
- Full `android/` deletion is deferred: about 30 test files read `android/app/...` resources/Kotlin/manifest (brand, notifications, launcher, share inbox, start-up handoff, etc.). They need a dedicated removal/adaptation pass after the Android-specific Dart imports are isolated.
- `server-patches/` contains one server-side `tcp-nodelay-sse` patch; not referenced by app build (only `REUSE.toml`); possible keep as server reference or move later.
- Next safe batch: isolate the 8 direct Android plugin imports behind platform adapters, then remove plugin deps and Android-only tests/shell together; or continue low-risk unused dependency cleanup only after proving each package.

## Batch 2B-1 progress (2026-12-28)

- Removed all direct Android plugin imports from `lib/`: `image_picker_android` (4 files) and `webview_flutter_android` (4 files); removed the Android-only photo-picker / WebView guard / asset-host / snapshot code paths from those files.
- `pubspec.yaml` no longer lists `image_picker_android` or `webview_flutter_android` as direct dependencies; `pubspec.lock` now marks them transitive (endorsed by `image_picker`/`webview_flutter`), not removable while those umbrella packages remain.
- Verified: `flutter analyze --no-pub` clean; `artifact_html_policy_test`, `screen_takeover_test`, `webview_render_gone_test`, `artifact_viewer_html_guard_test` 51 tests passed.
- `android/` directory still present: about 30 test files mix Android native contract checks with core Dart tests (`notifications/*`, `s1_client_rotation_test`, `sealed_local_files_test`, `nav_redirects_test`, `voice/*`, etc.). They need a dedicated strip/delete pass before deleting the shell. `scripts/` Android dev scripts and `assets/branding/android-launcher-splash.sha256` are part of that later shell-removal batch.

## Batch 2B-2 completed (2026-12-28)

- Stripped Android-native contract assertions from hybrid tests; deleted Android-only test files and Android-only scripts/tools (`scripts/*android*`, `scripts/dev.sh`, `scripts/open_scrcpy.sh`, Android l10n/QA tools, Python Android release tests).
- Deleted `android/` shell (207 tracked files), `assets/branding/android-launcher-splash.sha256`; cleaned `REUSE.toml`, `.coderabbit.yaml`, `.gitignore`, `tool/review/core_paths.txt` Android entries.
- Verified: `flutter analyze --no-pub` clean; 15 modified hybrid test files 224 tests passed; HAP build without `android/` EXIT=0 (22.7s), HAP 98,872,904 B, version 1.5.0/14069, sha256 `ea47248cd023e94dac013eec80cf74e9838adb561c614593db9e2109e5e93d81`.
- Remaining Android references in `tool/` (`tool/sbom/generate.py`, `tool/release/*`, `tool/qa/*`) and generated `sbom/` are documentation/release-tool debt; no runtime or Flutter test references remain.

## Batch 3 completed (2026-12-28): platform checks centralized

- Added `lib/core/platform/platform.dart` with `isOhosPlatform` and `isAndroidPlatform`; moved `isOhosPlatform` out of `lib/core/services/ohos_image_pick.dart`.
- Replaced direct `Platform.isAndroid` / `isOhosPlatform` checks in 16 `lib/core` files with the facade; 0 direct `Platform.is*` checks remain in `lib/core` outside `platform/platform.dart`.
- Behavior-preserving note: `isAndroidPlatform` uses `dart:io Platform.isAndroid` (not `defaultTargetPlatform`), so existing widget-test assumptions stay unchanged; OHOS behavior unchanged.
- Two stale branding assertions fixed in tests (`battery_optimization_prompt_test`, `voice_settings_screen_test`) to Counter/HarmonyOS strings.
- Verified: `flutter analyze --no-pub` clean; affected settings/battery/TTS/mascot/voice tests 110 passed; HAP build EXIT=0 (204.1s), HAP 98,889,500 B, version `1.5.0/14069`, sha256 `1359126a739f1bf0b26f35fbac87e6839980e5274ffe97298de53394ec4e524a`.
- Android release/QA tooling and generated `sbom/` references remain as documentation/release-tool debt (not runtime/build).

## Batch 4 completed (2026-12-28): dead Android branches, release tooling, unused deps

- Removed `isAndroidPlatform` and all pure-Android branches from `lib/core` (connection emulator loopback, Android notification settings rows, Android assistant settings, background-listener Android channels, voice notification card decoration, native appearance sync, Android secure-storage channels, Android TTS engine selection, Android memory profile, mascot suggestions). `lib/core/platform/platform.dart` now only exposes `isOhosPlatform`.
- Deleted Android release/QA tooling and generated SBOM: `tool/release/`, `tool/sbom/`, `sbom/`, Android release Python tests, `tool/qa/release_rehearsal.sh`, `.github/workflows/build-apk.yml`; removed Java/SBOM steps from `pr-quality.yml`; updated `a2ui_flag_build_test`.
- Removed unused direct dependencies: `cupertino_icons`, `flutter_animate`, `flutter_staggered_animations`, `go_router`, `json_annotation`; kept OHOS plugin packages (`shared_preferences_ohos`, `path_provider_ohos`, `webview_flutter_ohos`, `video_player_ohos`, `local_auth_ohos`) because they are the platform implementations.
- Verified: `flutter analyze --no-pub` clean; 12 tests 116 passed + listener tests 75 passed; HAP build EXIT=0 (163.4s), HAP 98,614,612 B, version `1.5.0/14069`, sha256 `66c37c485b7d540d90398c198811315762181f7bcf12471051082b79dc16b240`.
