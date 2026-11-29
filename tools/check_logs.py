#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Godot can exit zero after script failures: reject diagnostics explicitly."""
import argparse
from pathlib import Path

BAD = ('SCRIPT ERROR', 'Parse Error', 'ERROR:', 'UID duplicate', 'ObjectDB instances leaked', 'resources still in use')


def check(paths: list[Path], required: str = '') -> None:
    for path in paths:
        text = path.read_text()
        errors = [token for token in BAD if token in text]
        if errors or (required and required not in text):
            raise ValueError(f'{path.name}: diagnostics={errors}, required={required!r}')
    print(f'LOG_AUDIT_PASS files={len(paths)}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--require', default='')
    parser.add_argument('paths', nargs='+', type=Path)
    args = parser.parse_args()
    check(args.paths, args.require)
