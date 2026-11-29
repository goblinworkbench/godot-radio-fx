#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Rehearse actual distribution archives offline, including fresh addon imports."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import zipfile

import check_license
import check_logs
import check_metadata
import check_portability
import package_release


def check(root: Path, output: Path) -> dict:
    with tempfile.TemporaryDirectory(prefix='radio-fx-archive-') as temporary:
        scratch = Path(temporary)
        version = check_metadata.check(root)['version']
        for kind, package, suffix in [('source', package_release.package, '.tar.gz'),
                                      ('addon', package_release.package_addon, '-addon.zip')]:
            first = output / f'godot-radio-fx-{version}{suffix}'
            second = scratch / f'repeat-{kind}{suffix}'
            package(root, second, version)
            if first.read_bytes() != second.read_bytes():
                raise ValueError(f'{kind} archive was not reproducible')
            print(f'ARCHIVE_REPRODUCIBLE kind={kind}', flush=True)

        source = scratch / 'source'
        source.mkdir()
        with tarfile.open(output / f'godot-radio-fx-{version}.tar.gz') as archive:
            archive.extractall(source, filter='data')
        source = source / f'godot-radio-fx-{version}'
        source_count = check_license.check(source)
        for name in check_license.files(root):
            if (source / name).read_bytes() != (root / name).read_bytes():
                raise ValueError(f'archive source differs: {name}')

        fixture = scratch / 'zip-project'
        fixture.mkdir()
        expected = {name for name in check_license.files(root) if name.startswith('addons/radio_fx/')
                    and not name.startswith('addons/radio_fx/tests/')}
        with zipfile.ZipFile(output / f'godot-radio-fx-{version}-addon.zip') as archive:
            if set(archive.namelist()) != expected:
                raise ValueError('addon ZIP inventory differs')
            archive.extractall(fixture)
        (fixture / 'project.godot').write_bytes((root / 'project.godot').read_bytes())
        environment = os.environ.copy()
        for name in ['config', 'data', 'cache', 'tmp']:
            directory = scratch / 'xdg' / name
            directory.mkdir(parents=True, exist_ok=True)
            environment[{'config': 'XDG_CONFIG_HOME', 'data': 'XDG_DATA_HOME',
                        'cache': 'XDG_CACHE_HOME', 'tmp': 'TMPDIR'}[name]] = str(directory)
        probe_output = output / 'addon-zip'
        probe_output.mkdir(exist_ok=True)
        for name, arguments, marker in [
            ('import.log', ['--editor', '--import', '--quit'], ''),
            ('demo.log', ['--', '--smoke-ui'], 'RADIO_FX_UI_SMOKE_OK'),
        ]:
            path = probe_output / name
            with path.open('w') as log:
                subprocess.run(['godot', '--headless', '--path', str(fixture), *arguments],
                               stdout=log, stderr=subprocess.STDOUT, timeout=180, check=True, env=environment)
            check_logs.check([path], marker)
        check_portability.check(fixture, probe_output)
        result = {'source_files': source_count, 'addon_files': len(expected),
                  'source_reproducible': True, 'addon_reproducible': True,
                  'addon_direct_smoke': True, 'addon_relocated_smoke': True, 'gut_bundled': False}
        (output / 'archive-rehearsal.json').write_text(json.dumps(result, indent=2) + '\n')
        print('RADIO_FX_ARCHIVE_REHEARSAL_PASS ' + json.dumps(result, sort_keys=True))
        return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    parser.add_argument('--root', type=Path, default=check_license.ROOT)
    args = parser.parse_args()
    check(args.root, args.output)
