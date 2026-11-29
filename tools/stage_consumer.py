#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Stage a read-only source into a NEW scratch directory with a vendored addon.

No Git operations. No network. Never overwrites an existing destination.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import shutil

import check_license

EXCLUDED = {'.git', '.godot', '.agents', '.aws', '.codex', '.cache', '.xdg', '__pycache__', 'build', 'artifacts'}


def stage(source: Path, destination: Path, addon_repo: Path) -> None:
    source = source.resolve(strict=True)
    destination = destination.resolve()
    addon_repo = addon_repo.resolve(strict=True)
    if destination.exists() or destination.is_symlink():
        raise ValueError('Consumer scratch destination must not exist')
    if any(destination.is_relative_to(tree) or tree.is_relative_to(destination) for tree in (source, addon_repo)):
        raise ValueError('Consumer scratch, source and addon repository must not overlap')
    check_license.check(addon_repo)
    if (source / 'vendor/godot-radio-fx').exists():
        raise ValueError('Source already contains the chosen vendor path')
    if not (source / 'project.godot').is_file():
        raise ValueError('Source must be a Godot project')
    # Do not traverse source links: a fixture must be self-contained.
    for path in source.rglob('*'):
        if any(part in EXCLUDED for part in path.relative_to(source).parts):
            continue
        if path.is_symlink():
            raise ValueError('Source fixture contains a symlink')
    shutil.copytree(source, destination, symlinks=True,
                    ignore=shutil.ignore_patterns(*EXCLUDED))
    runtime = destination / 'addons/radio_fx'
    if runtime.exists():
        shutil.rmtree(runtime)
    vendor = destination / 'vendor'
    # Caller-owned scratch copy only; ignore the vendored repository's test project.
    vendor.mkdir(exist_ok=True)
    (vendor / '.gdignore').write_text('')
    repository = vendor / 'godot-radio-fx'
    repository.mkdir()
    for name in check_license.files(addon_repo):
        target = repository / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(addon_repo / name, target)
    runtime.parent.mkdir(exist_ok=True)
    runtime.symlink_to('../vendor/godot-radio-fx/addons/radio_fx', target_is_directory=True)
    print('CONSUMER_STAGE_PASS mode=vendored-repository addon=symlink source_modified=false')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--addon-repo', type=Path, default=check_license.ROOT)
    args = parser.parse_args()
    stage(args.source, args.destination, args.addon_repo)
