#!/bin/sh
exec ${COUNTER_SDK:?set COUNTER_SDK to command-line-tools/sdk}/default/openharmony/native/llvm/bin/aarch64-unknown-linux-ohos-clang \
  --target=aarch64-linux-ohos \
  --sysroot=${COUNTER_SDK:?set COUNTER_SDK to command-line-tools/sdk}/default/openharmony/native/sysroot \
  -D__MUSL__ "$@"
