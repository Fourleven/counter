# Upstream Base

- Upstream: `xP3ta/hermes-console` (GPL-3.0-only)
- Base version: v1.5.0
- Base upstream commit: `4fb32bc` (`chore(reuse): licencia del logo de Antigravity en REUSE.toml`)
- Local tag: `upstream-base/1.5.0`
- Counter baseline commit: `fbd57c3` (`chore: take over full source tree baseline for Counter (upstream v1.5.0)`)
- Remotes:
  - `origin` -> `git@github.com:Fourleven/counter.git` (our repository; not pushed in batch 0)
  - `upstream` -> `git@github.com:xP3ta/hermes-console.git` (read-only reference)

## What was captured

The baseline commit captures the full working tree used to build 14069: upstream 1.5.0 source + Counter's current changes, including `ohos/`, `lib/core/counter/`, `lib/core/widgets/counter/`, `MODIFICATIONS.md`, and tests. Build outputs, `.dart_tool/`, `build/`, `ohos/entry/build/`, `node_modules/`, `oh_modules/`, and `local.properties` remain ignored and are not committed.

The current working tree had already removed upstream docs/branding screenshots and replaced branding; those deletions are part of the baseline snapshot. The original upstream versions stay available through `upstream-base/1.5.0` and the `upstream` remote.

## Upstream sync rule

`upstream` is never merged wholesale after pruning. For each upstream release: read release notes, inspect `git diff upstream-base/...` or `git diff <old>..<new>`, classify changes as shared core fix/security, wanted feature, or platform-shell/Android-only, port selectively, and record results in `UPSTREAM_SYNC.md`.
