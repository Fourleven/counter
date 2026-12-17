# In-app tsnet node (native)

Go source for `libhermes_tsnet.so`: an in-app Tailscale `tsnet` node plus the
local HTTP / CONNECT proxy the Flutter layer talks to (see
`lib/core/services/tsnet_ffi.dart`, `embedded_tunnel_connector.dart`).

The prebuilt `.so` is checked in at
`overlay-v2/platform/ohos/entry/libs/arm64-v8a/libhermes_tsnet.so`.

## Build

Needs a Go toolchain that supports `GOOS=openharmony` (we used a patched Go
under `native/ohos-go`) and the HarmonyOS command-line SDK.

```sh
export COUNTER_SDK=~/harmony-port/toolchain/command-line-tools/sdk
CGO_ENABLED=1 GOOS=openharmony GOARCH=arm64 CC="$PWD/ohos-clang.sh" \
  go build -buildmode=c-shared \
    -o ../../platform/ohos/entry/libs/arm64-v8a/libhermes_tsnet.so .
```

`ohos-clang.sh` is a thin wrapper around the SDK's
`aarch64-unknown-linux-ohos-clang` with `-D__MUSL__`.
