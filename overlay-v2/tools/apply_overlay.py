#!/usr/bin/env python3
"""Apply the 411 HarmonyOS overlay to a clean console checkout."""
from __future__ import annotations

import argparse
import hashlib
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OVERLAY = HERE.parent
PATCHES = OVERLAY / 'patches'
DEFAULT_FLUTTER = Path(os.environ.get(
    'COUNTER_FLUTTER',
    Path.home() / 'harmony-port/toolchain/flutter-ohos-3.47.9/bin/flutter',
))
DEFAULT_SDK = Path(os.environ.get(
    'COUNTER_SDK',
    Path.home() / 'harmony-port/toolchain/command-line-tools/sdk',
))


def run(cmd: list[str], cwd: Path, env: dict[str, str] | None = None, check: bool = True) -> subprocess.CompletedProcess:
    p = subprocess.run(cmd, cwd=cwd, env=env, text=True, capture_output=True)
    if p.stdout:
        print(p.stdout.rstrip())
    if p.stderr:
        print(p.stderr.rstrip(), file=sys.stderr)
    if check and p.returncode != 0:
        raise SystemExit(f'command failed ({p.returncode}): {" ".join(cmd)}')
    return p


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('root', help='clean console checkout')
    ap.add_argument('--flutter', default=str(DEFAULT_FLUTTER))
    ap.add_argument('--sdk', default=str(DEFAULT_SDK))
    ap.add_argument('--force', action='store_true', help='replace an existing ohos/ shell')
    ap.add_argument('--skip-shell', action='store_true')
    ap.add_argument('--build', action='store_true')
    args = ap.parse_args()
    root = Path(args.root).resolve()
    env = os.environ.copy()
    env['DEVECO_SDK_HOME'] = args.sdk
    env['OHOS_SDK_HOME'] = args.sdk
    env['PATH'] = str(Path(args.flutter).parent) + os.pathsep + env.get('PATH', '')

    if not args.skip_shell:
        run([sys.executable, str(HERE / 'bootstrap_ohos.py'), str(root),
             '--flutter', args.flutter, '--sdk', args.sdk] +
            (['--force'] if args.force else []), cwd=root, env=env)

    conflicts: list[str] = []
    for patch in sorted(PATCHES.glob('*.patch')):
        print(f'patch: {patch.name}')
        p = subprocess.run(['git', 'apply', '--3way', '--whitespace=nowarn', str(patch)],
                           cwd=root, env=env, text=True, capture_output=True)
        if p.stdout:
            print(p.stdout.rstrip())
        if p.stderr:
            print(p.stderr.rstrip(), file=sys.stderr)
        if p.returncode != 0:
            q = subprocess.run(['git', 'diff', '--name-only', '--diff-filter=U'],
                               cwd=root, text=True, capture_output=True)
            files = [x for x in q.stdout.splitlines() if x]
            conflicts.extend(files)
            print(f'CONFLICT {patch.name}: {", ".join(files) or "unknown"}')

    run([sys.executable, str(HERE / 'pubspec_overlay.py'), str(root)], cwd=root, env=env)
    run([sys.executable, str(HERE / 'branding.py'), str(root)], cwd=root, env=env)
    run([args.flutter, 'pub', 'get'], cwd=root, env=env)
    run([args.flutter, 'gen-l10n'], cwd=root, env=env)

    if args.build:
        run([args.flutter, 'build', 'hap', '--release', '--no-codesign'], cwd=root, env=env)

    if conflicts:
        print('RESULT: CONFLICTS: ' + ', '.join(dict.fromkeys(conflicts)))
        return 1
    print('RESULT: OK')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
