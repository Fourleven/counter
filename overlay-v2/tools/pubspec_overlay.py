#!/usr/bin/env python3
"""Add the HarmonyOS dependencies and native-assets hook to a pubspec.yaml.

Idempotent: existing entries are kept as-is (the upstream may already carry a
newer version).  The upstream `version:` line is never touched.
"""
from __future__ import annotations

import sys
from pathlib import Path

DEPS = {
    'shared_preferences_ohos': '^2.2.0',
    'path_provider_ohos': '^2.2.1',
    'url_launcher_ohos': '^6.3.0',
    'sqflite_common_ffi': '^2.4.2+1',
    'webview_flutter_ohos': '^3.15.0',
    'video_player_ohos': '^1.0.0',
    'local_auth_ohos': '^1.0.0',
}

# shared_preferences_ohos 2.2.0 is for shared_preferences 2.2.2 and sends the
# wrong Pigeon payload to the native Preferences API on 2.5.x (401 "key must
# be string"). Track the 2.5.5-compatible OHOS tag instead.
GIT_DEPS = {
    'shared_preferences_ohos': {
        'url': 'https://gitcode.com/CPF-Flutter/flutter_packages.git',
        'ref': 'shared_preferences-v2.5.5-ohos-1.0.0',
        'path': 'packages/shared_preferences/shared_preferences_ohos',
    },
}

HOOK = """hooks:
  user_defines:
    sqlite3:
      # HarmonyOS has no prebuilt sqlite3 asset; use the OHOS-built library
      # bundled under ohos/entry/libs/arm64-v8a/libsqlite3.so.
      source: system
"""


def main() -> int:
    if len(sys.argv) != 2:
        print('usage: pubspec_overlay.py <project-root>', file=sys.stderr)
        return 2
    path = Path(sys.argv[1]) / 'pubspec.yaml'
    lines = path.read_text().splitlines()
    text = '\n'.join(lines) + '\n'

    # Remove the old dev-dependency line; it becomes a runtime dependency.
    lines = [
        line for line in lines
        if line.strip() != 'sqflite_common_ffi: ^2.4.2+1'
    ]

    # Ensure all deps in the dependencies block.
    dep_start = next(i for i, line in enumerate(lines) if line == 'dependencies:')
    dep_end = next(i for i in range(dep_start + 1, len(lines))
                   if lines[i] and not lines[i].startswith(' '))
    block = '\n'.join(lines[dep_start:dep_end])
    additions = []
    for name, version in DEPS.items():
        if f'{name}:' in block:
            continue
        if name in GIT_DEPS:
            g = GIT_DEPS[name]
            additions.append(
                f'  {name}:\n'
                f'    git:\n'
                f'      url: {g["url"]}\n'
                f'      ref: {g["ref"]}\n'
                f'      path: {g["path"]}'
            )
        else:
            additions.append(f'  {name}: {version}')
    if additions:
        lines[dep_start + 1:dep_start + 1] = additions

    # Add the hook before the flutter: section.
    text = '\n'.join(lines) + '\n'
    if '\nhooks:' not in text and not text.startswith('hooks:'):
        marker = '\nflutter:\n'
        if marker not in text:
            print('pubspec: no flutter: section found', file=sys.stderr)
            return 1
        text = text.replace(marker, '\n' + HOOK + marker, 1)

    path.write_text(text)
    print(f'pubspec: updated {path}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
