#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run only the addon and procedural demo at a relocated path, without GUT."""
from pathlib import Path
import shutil
import subprocess
import tempfile

import check_logs


def check(root: Path, output: Path) -> None:
    with tempfile.TemporaryDirectory(prefix='radio-fx-portability-') as scratch:
        fixture = Path(scratch)
        target = fixture / 'modules/receiver_fx'
        shutil.copytree(root / 'addons/radio_fx', target,
                        ignore=shutil.ignore_patterns('tests', '.godot', '__pycache__'))
        project = (root / 'project.godot').read_text().replace(
            'res://addons/radio_fx/', 'res://modules/receiver_fx/')
        (fixture / 'project.godot').write_text(project)
        for name, arguments, required in [
            ('relocated-import.log', ['--editor', '--import', '--quit'], ''),
            ('relocated-demo.log', ['--', '--smoke-ui'], 'RADIO_FX_UI_SMOKE_OK'),
        ]:
            path = output / name
            with path.open('w') as log:
                subprocess.run(['godot', '--headless', '--path', str(fixture), *arguments],
                               stdout=log, stderr=subprocess.STDOUT, timeout=120, check=True)
            check_logs.check([path], required)
    print('RADIO_FX_PORTABILITY_PASS path=modules/receiver_fx gut=absent external_assets=0')


if __name__ == '__main__':
    check(Path('/work'), Path('/output'))
