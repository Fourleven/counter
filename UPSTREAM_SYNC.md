# Upstream Sync Log

Format: date | upstream version/commit | change | decision | files/tests

## Initial baseline

- 2026-12-28 | `v1.5.0` (`4fb32bc`) | full upstream source baseline imported as `upstream-base/1.5.0` | captured current Counter tree as baseline commit `fbd57c3`; docs commit `8bb2347`; test fakes aligned commit `eac78b3`; no pruning yet | `flutter analyze --no-pub` clean; targeted tests passed; baseline HAP build EXIT=0 (98,889,384 B, sha256 `931bd360e1c0f9acc8b620a5f01cda1010fc18f27e346445a7d4dd35027e4fde`, version 1.5.0/14069); see `UPSTREAM_BASE.md`, `OWNERSHIP.md`
