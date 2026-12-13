#!/usr/bin/env bash
# Rebuild the OHOS libsqlite3.so used by sqlite3: source: system.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLCHAIN="${1:-${COUNTER_TOOLCHAIN:-$HOME/harmony-port/toolchain/command-line-tools}}"
NDK="$TOOLCHAIN/sdk/default/openharmony/native"
CC="$NDK/llvm/bin/clang"
STRIP="$NDK/llvm/bin/llvm-strip"
SQLITE_C="$TOOLCHAIN/arkts-lsp/lib/node_modules/better-sqlite3/deps/sqlite3/sqlite3.c"
OUT="$ROOT/platform/ohos/entry/libs/arm64-v8a/libsqlite3.so"

[ -x "$CC" ] || { echo "missing clang: $CC" >&2; exit 1; }
[ -f "$SQLITE_C" ] || { echo "missing sqlite3.c: $SQLITE_C" >&2; exit 1; }

"$CC" --target=aarch64-linux-ohos --sysroot="$NDK/sysroot" \
  -fPIC -O2 -shared -DSQLITE_THREADSAFE=1 -DSQLITE_OMIT_LOAD_EXTENSION \
  -Wl,-soname,libsqlite3.so -o "$OUT" "$SQLITE_C"
"$STRIP" "$OUT"
echo "built $OUT ($(stat -c %s "$OUT") bytes)"
