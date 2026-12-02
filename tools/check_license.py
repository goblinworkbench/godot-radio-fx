#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline licence provenance/inventory and publication boundary gate (stdlib only)."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = 'docs/provenance.json'
AUDIT = 'docs/LICENSE_AUDIT.md'
LISTENING_DEMO = 'docs/media/radio-fx-demo.wav'
STORE_THUMBNAIL = 'docs/media/thumbnail.png'
IGNORED = {'.git', '.godot', '.agents', '.aws', '.codex', '.xdg', '.cache', '__pycache__', 'build'}
BANNED = re.compile('|'.join(('dead' + r'[\s_-]*' + 'air', 'cold' + 'water', 'co' + 'dy')), re.I)
CODE_SUFFIXES = {'.gd', '.py', '.sh'}


def files(root: Path) -> list[str]:
    result = []
    for path in sorted(root.rglob('*')):
        rel = path.relative_to(root)
        parts = rel.parts
        if any(part in IGNORED for part in parts):
            continue
        if parts[:2] == ('addons', 'gut'):
            continue
        if parts[0] == 'artifacts' and str(rel) != 'artifacts/.gdignore':
            continue
        if parts[:2] == ('tools', 'downloads') and path.name != '.gitignore':
            continue
        if path.is_symlink():
            raise ValueError(f'Publication symlink is not allowed: {rel}')
        if path.is_file():
            result.append(rel.as_posix())
    return result


def audit_table(entries: dict) -> str:
    lines = [
        '# Licence audit', '',
        'Every published file is listed below. MIT applies to the addon, interactive demo, tests,',
        'tooling and documentation. The imported addon already supplied an MIT licence;',
        'each imported code file had an MIT SPDX header. Resource/scene/UID files were',
        'reviewed as accompanying addon material. No contradictory notice or bundled',
        'third-party audio, font, image or code was found. Demo screenshots are original.',
        'The listening demo is original synthesized speech and DSP audio dedicated under CC0 1.0.', '',
        'Imported source hashes identify the exact reviewed input before extraction edits.',
        'They are evidence of the reviewed snapshot, not a substitute for rights-holder',
        'confirmation. New extraction work is MIT under the root LICENSE. GUT and tool',
        'dependencies are fetched separately, retain their own notices and are excluded',
        'from the release. See [toolchain notices](TOOLCHAIN.md).', '',
        '| File | Licence | Origin | Reviewed source SHA-256 |',
        '| --- | --- | --- | --- |',
    ]
    for name, entry in sorted(entries.items()):
        source = entry.get('source_path', '')
        origin = f'Imported `{source}`; MIT' if source else 'Original extraction work; MIT'
        if name == LISTENING_DEMO:
            origin = 'Original listening demo with eSpeak NG speech and Godot DSP'
        elif name == STORE_THUMBNAIL:
            origin = 'Store thumbnail based on the Radio FX icon; MIT'
        elif 'media_sha256' in entry:
            origin = 'Godot demo screenshot; MIT'
        lines.append(f'| `{name}` | {entry["license"]} | {origin} | {entry.get("source_sha256", "—")} |')
    return '\n'.join(lines) + '\n'


def check(root: Path = ROOT, write: bool = False) -> int:
    manifest = json.loads((root / MANIFEST).read_text())
    entries = manifest['files']
    actual = set(files(root))
    recorded = set(entries)
    if actual != recorded:
        raise ValueError(f'Inventory mismatch: unaudited={sorted(actual-recorded)}, missing={sorted(recorded-actual)}')
    if (root / 'LICENSE').read_text() != (root / 'addons/radio_fx/LICENSE').read_text():
        raise ValueError('Root and addon licences differ')
    if 'MIT License' not in (root / 'LICENSE').read_text():
        raise ValueError('Missing MIT licence')
    media_count = 0
    for name, entry in entries.items():
        if name == LISTENING_DEMO:
            data = (root / name).read_bytes()
            if (entry['license'] != 'CC0-1.0' or not data.startswith(b'RIFF') or data[8:12] != b'WAVE'
                    or hashlib.sha256(data).hexdigest() != entry.get('media_sha256')):
                raise ValueError(f'Reviewed listening demo changed: {name}')
            continue
        if entry['license'] != 'MIT':
            raise ValueError(f'Unreviewed licence: {name}')
        if entry.get('source_path') and not re.fullmatch('[0-9a-f]{64}', entry.get('source_sha256', '')):
            raise ValueError(f'Missing reviewed source hash: {name}')
        path = root / name
        data = path.read_bytes()
        if name in {'LICENSE', 'addons/radio_fx/LICENSE'} and entry.get('source_sha256'):
            if hashlib.sha256(data).hexdigest() != entry['source_sha256']:
                raise ValueError(f'Preserved MIT notice changed: {name}')
        if (path.parent == root / 'docs/media' and path.suffix == '.png'
                and 'media_sha256' in entry):
            if (not data.startswith(b'\x89PNG\r\n\x1a\n')
                    or hashlib.sha256(data).hexdigest() != entry['media_sha256']):
                raise ValueError(f'Reviewed PNG changed: {name}')
            if name != STORE_THUMBNAIL:
                media_count += 1
            continue
        try:
            text = data.decode('utf-8')
        except UnicodeDecodeError:
            raise ValueError(f'Unreviewed binary asset: {name}') from None
        if BANNED.search(name) or BANNED.search(text):
            raise ValueError(f'Host-specific text in {name}')
        if path.suffix in CODE_SUFFIXES or path.name.endswith('Containerfile'):
            if 'SPDX-License-Identifier: MIT' not in '\n'.join(text.splitlines()[:4]):
                raise ValueError(f'Missing MIT SPDX header: {name}')
    expected = audit_table(entries)
    if write:
        (root / AUDIT).write_text(expected)
    elif (root / AUDIT).read_text() != expected:
        raise ValueError('Licence audit table is stale; run tools/check_license.py --write after review')
    print(f'LICENSE_AUDIT_PASS files={len(actual)} license=MIT host_text=0 reviewed_screenshots={media_count}')
    return len(actual)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write', action='store_true')
    parser.add_argument('--root', type=Path, default=ROOT)
    args = parser.parse_args()
    try:
        check(args.root, args.write)
    except (ValueError, OSError, KeyError) as error:
        print(f'LICENSE_AUDIT_FAIL {error}', file=sys.stderr)
        sys.exit(1)
