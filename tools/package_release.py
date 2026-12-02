#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Create a deterministic source archive using only the reviewed release inventory."""
from __future__ import annotations

import argparse
import gzip
import hashlib
from io import BytesIO
from pathlib import Path
import re
import tarfile
import zipfile

import check_license


def package(root: Path, output: Path, version: str) -> str:
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:-[a-z0-9.]+)?', version):
        raise ValueError('Use a semantic version without path separators')
    check_license.check(root)
    names = check_license.files(root)
    if output.resolve().is_relative_to(root.resolve()) and output.resolve().relative_to(root.resolve()).as_posix() in names:
        raise ValueError('Archive cannot overwrite a source file')
    output.parent.mkdir(parents=True, exist_ok=True)
    # Stable metadata and compression: no usernames, machine paths or wall clock.
    with output.open('wb') as target:
        with gzip.GzipFile(filename='', mode='wb', fileobj=target, mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode='w|', format=tarfile.PAX_FORMAT) as archive:
                for name in names:
                    path = root / name
                    data = path.read_bytes()
                    info = tarfile.TarInfo(f'godot-radio-fx-{version}/{name}')
                    info.mode = 0o755 if path.stat().st_mode & 0o111 else 0o644
                    info.size = len(data)
                    archive.addfile(info, BytesIO(data))
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    print(f'RELEASE_ARCHIVE_PASS files={len(names)} sha256={digest}')
    return digest


def package_addon(root: Path, output: Path, version: str) -> str:
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:-[a-z0-9.]+)?', version):
        raise ValueError('Use a semantic version without path separators')
    check_license.check(root)
    names = check_license.files(root)
    if output.resolve().is_relative_to(root.resolve()) and output.resolve().relative_to(root.resolve()).as_posix() in names:
        raise ValueError('Archive cannot overwrite a source file')
    names = [name for name in names if name.startswith('addons/radio_fx/')
             and not name.startswith('addons/radio_fx/tests/')]
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name in names:
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = (0o100644 << 16)
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, (root / name).read_bytes(), compresslevel=9)
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    print(f'ADDON_ARCHIVE_PASS version={version} files={len(names)} sha256={digest}')
    return digest


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=check_license.ROOT)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--version', default='0.1.1')
    parser.add_argument('--format', choices=['source', 'addon'], default='source')
    args = parser.parse_args()
    (package_addon if args.format == 'addon' else package)(args.root, args.output, args.version)
