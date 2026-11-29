#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
python - <<'PY'
from pathlib import Path
import shutil
def ignore(directory, names):
    relative = Path(directory).relative_to('/input').as_posix()
    if relative == 'artifacts':
        return set(names) - {'.gdignore'}
    if relative == 'tools/downloads':
        return set(names) - {'.gitignore'}
    return set(names) & {'.git', '.agents', '.aws', '.codex', '.godot', 'gut', '.xdg', '__pycache__', 'build'}
shutil.copytree('/input', '/work', dirs_exist_ok=True, ignore=ignore)
for name in ['config', 'data', 'cache', 'tmp']:
    Path('/work/.xdg', name).mkdir(parents=True, exist_ok=True)
PY
export XDG_CONFIG_HOME=/work/.xdg/config
export XDG_DATA_HOME=/work/.xdg/data
export XDG_CACHE_HOME=/work/.xdg/cache
export TMPDIR=/work/.xdg/tmp
export MPLCONFIGDIR=/work/.xdg/matplotlib
RADIO_FX_STATUS=0
trap 'cp -a /output/. /artifacts/' EXIT
cd /work
bash tools/in_container.sh "${1:-test}" || RADIO_FX_STATUS=$?
exit "$RADIO_FX_STATUS"
