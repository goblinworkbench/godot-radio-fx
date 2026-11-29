#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Validate the copy-ready Godot Asset Store listing fields."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]


def check(root: Path = ROOT) -> dict:
    data = json.loads((root / 'asset-store.json').read_text())
    expected = {
        'title': 'Godot Radio FX', 'author': 'Goblin Workbench', 'license': 'MIT',
        'type': 'Addon', 'price': 'Free', 'install_path': 'addons/radio_fx',
        'minimum_godot_version': '4.5.1', 'tested_godot_versions': ['4.5.1', '4.7.2'],
        'source_url': 'https://github.com/goblinworkbench/godot-radio-fx',
    }
    for field, value in expected.items():
        if data.get(field) != value:
            raise ValueError(f'Unexpected {field}: expected {value!r}')
    version = data.get('version', '')
    if not isinstance(version, str) or not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:-[a-z0-9.]+)?', version):
        raise ValueError('Invalid semantic version')
    for name in ['README.md', 'addons/radio_fx/README.md', 'CHANGELOG.md']:
        if version not in (root / name).read_text():
            raise ValueError(f'Version missing from {name}')
    if f'config/version="{version}"' not in (root / 'project.godot').read_text():
        raise ValueError('Project version differs from release metadata')
    for field in ['publisher_slug', 'asset_slug']:
        if not isinstance(data.get(field), str) or not re.fullmatch(r'[a-z0-9]+(?:-[a-z0-9]+)*', data[field]):
            raise ValueError(f'Invalid {field}')
    for field in ['summary', 'description', 'ai_usage_disclosure', 'changelog']:
        if not isinstance(data.get(field), str) or not data[field].strip():
            raise ValueError(f'Provide {field}')
    tags = data.get('tags')
    if not isinstance(tags, list) or not tags or not all(isinstance(tag, str) and tag.strip() for tag in tags):
        raise ValueError('Provide listing tags')
    print(f'ASSET_METADATA_PASS version={version} author=Goblin_Workbench')
    return data


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    args = parser.parse_args()
    try:
        check(args.root)
    except (ValueError, OSError, KeyError, TypeError) as error:
        print(f'ASSET_METADATA_FAIL {error}', file=sys.stderr)
        sys.exit(1)
