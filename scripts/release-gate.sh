#!/usr/bin/env bash
# Release gate: fail if personal/upstream identifiers leak into shipped code.
set -euo pipefail
cd "$(dirname "$0")/.."
PATTERN='xP3ta|xpetalab|tskey-auth'
# LICENSE/NOTICE are the only allowed upstream attribution homes.
if rg -n --hidden --glob '!LICENSE' --glob '!NOTICE' --glob '!THIRD_PARTY_NOTICES.md' --glob '!MODIFICATIONS.md' --glob '!docs/**' --glob '!lib/core/widgets/legacy_bridge_removal_help.dart' --glob '!lib/core/screens/themes_screen.dart' --glob '!README.md' --glob '!assets/branding/README.md' --glob '!ohos/entry/build/**' --glob '!build/**' "$PATTERN" lib ohos assets; then
  echo "release gate: FAILED" >&2
  exit 1
fi
echo "release gate: OK"
