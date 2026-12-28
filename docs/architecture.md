# Counter Architecture Map

> Current as of 14074. Source is truth; this map points to the real files.

## Product shape

Counter is a HarmonyOS-first client for **Hermes Agent**. The current codebase is a complete fork of `xP3ta/hermes-console` v1.5.0 with a HarmonyOS host, an in-app tsnet node, and Counter connection/chat-room changes.

The current product is Hermes-first. Shared agent contracts and workspace models are groundwork for future adapters; they are not exposed as a general multi-agent platform yet.

## Entry points

- Flutter app: `lib/main.dart`
- HarmonyOS host: `ohos/entry/src/main/ets/entryability/EntryAbility.ets`
- HarmonyOS plugin bridge: `ohos/entry/src/main/ets/plugins/hermes/HermesNativePlugins.ets` and per-plugin `Port*Plugin.ets`
- Native libs bundled by the OHOS host: `ohos/entry/libs/arm64-v8a/libhermes_tsnet.so`, `libsqlite3.so`

## Layers

- **App shell / navigation**: `lib/core/screens/` (onboarding, chat, home, settings, connection management, rooms, etc.)
- **Chat and session state**: `active_chat_service.dart`, `tui_gateway_client.dart`, `connection_manager.dart`, `native_session_store.dart`, `chat_draft_store.dart`
- **Connection**: direct Dashboard / SSH / in-app tsnet node; `embedded_route.dart`, `embedded_tunnel_connector.dart`, `local_proxy_socket.dart`, `local_proxy_http_overrides.dart`, `tsnet_ffi.dart`, `tsnet_auto.dart`
- **Connection truth / stability**: `connectivity_truth.dart`, `connection_status.dart`, `connection_keepalive.dart`, `switch_diagnostics.dart`, `crash_surface.dart`
- **Rooms**: hosted rooms come from Hermes `groups.*`; `lib/core/services/room_host_registry.dart` caches which connection hosts each seen room, and `lib/core/bots/ui/room/room_widgets.dart` resolves member/connection labels. The host gateway remains the room authority.
- **Agent contracts (groundwork)**: `lib/core/agents/agent_contract.dart` defines `AgentMember`, roles, workspace/task leases and permission ordering. Only Hermes is connected today.
- **Notifications / background**: `lib/core/services/notifications/` + OHOS native plugins
- **Storage / security**: `secure_storage.dart`, `cold_start_store.dart`, `app_lock.dart`, `sealed_local_files.dart`
- **UI and design**: `lib/core/theme/`, `lib/core/widgets/`, Counter components in `lib/core/widgets/counter/` and `lib/core/counter/`
- **Localization**: `lib/l10n/` (generated `app_localizations*.dart` is ignored)
- **Platform shell**: `ohos/` is the only target; the Android shell and Android-only dependencies were removed.

## Main data flows

1. **Connect**: onboarding/settings -> connection draft/manager -> direct HTTP/WS or embedded tsnet route -> `127.0.0.1:<local port>` -> Hermes gateway (`/login`, API, WebSocket).
2. **Chat**: chat screen -> active chat service -> gateway WebSocket -> streamed events -> state/projection -> widgets.
3. **Approval / follow-up**: chat event -> approval dock / interactive prompt -> gateway response.
4. **Notification/background**: background listener/native plugins -> notification service -> app/notification tap -> session resume.
5. **Rooms**: current gateway `groups.*` -> room list; `RoomHostRegistry` keeps last-seen rooms per saved connection; remote room tile switches to the host connection and opens the room from that host's snapshot.

## Build and verification

- Flutter/Dart project root; OHOS HAP build uses the OHOS Flutter toolchain and `ohos/` host.
- Gates: `flutter analyze --no-pub`, relevant tests, `flutter build hap --release --no-codesign`, then real-device smoke when a phone is connected.
- `pubspec.yaml` still uses package name `hermes_android`; renaming is deferred because it touches imports.

## Boundaries / rules

- New Counter UI belongs in `lib/core/widgets/counter/` or `lib/core/counter/`; new features should go into feature modules rather than growing `chat_screen.dart`.
- Platform-specific code goes behind `lib/core/platform/`; no direct `Platform.is*` checks in `lib/core` outside the facade.
- Upstream sync is selective; see `UPSTREAM_BASE.md`.
- Repository content is build source, configuration and release docs only; research notes and working drafts stay outside the repo.

## Known giant files (do not rewrite casually)

- `lib/core/screens/chat_screen.dart` (~32.7k lines)
- `lib/core/services/active_chat_service.dart` (~40.9k lines)
- Generated l10n files are excluded from refactor decisions.
