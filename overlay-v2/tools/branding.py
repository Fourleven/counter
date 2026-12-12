#!/usr/bin/env python3
"""Apply the 411/Counter branding and HarmonyOS wording to ARB files.

Only string values are changed.  New keys are added from l10n-extra.json when
the upstream does not already provide them, so a 1.5 tree keeps its new strings.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

REPLACEMENTS = (
    ('Hermes Console', 'Counter'),
    ('Console', 'Counter'),
    ('XPeta Lab', 'the 411 studio'),
    ('XPet Lab', 'the 411 studio'),
    ('Android', 'HarmonyOS'),
)


def walk(value):
    if isinstance(value, str):
        for old, new in REPLACEMENTS:
            value = value.replace(old, new)
        return value
    if isinstance(value, list):
        return [walk(item) for item in value]
    if isinstance(value, dict):
        return {key: walk(item) for key, item in value.items()}
    return value


def main() -> int:
    if len(sys.argv) != 2:
        print('usage: branding.py <project-root>', file=sys.stderr)
        return 2
    root = Path(sys.argv[1])
    here = Path(__file__).resolve().parent.parent
    extra = json.loads((here / 'l10n-extra.json').read_text())
    changed = 0
    for path in sorted((root / 'lib/l10n').glob('app_*.arb')):
        lang = path.stem.removeprefix('app_')
        data = json.loads(path.read_text())
        data = walk(data)
        for key, value in extra.get(lang, {}).items():
            data.setdefault(key, value)
        path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')
        changed += 1
    print(f'branding: updated {changed} ARB files')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
