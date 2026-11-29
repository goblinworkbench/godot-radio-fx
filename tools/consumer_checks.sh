#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Run INSIDE the optional consumer container, with caller-owned scratch at /input.
set -euo pipefail
python - <<'PY'
from pathlib import Path
import shutil
shutil.copytree('/input', '/work', dirs_exist_ok=True, symlinks=True,
                ignore=shutil.ignore_patterns('.git', '.godot', 'artifacts', 'build', '.xdg'))
for name in ['config', 'data', 'cache', 'tmp']:
    Path('/work/.xdg', name).mkdir(parents=True, exist_ok=True)
shutil.copytree('/opt/export_templates', '/work/.xdg/data/godot/export_templates', dirs_exist_ok=True)
shutil.copytree('/opt/radio-fx-gut/Gut-9.5.0/addons/gut', '/work/addons/gut', dirs_exist_ok=True)
PY
export XDG_CONFIG_HOME=/work/.xdg/config
export XDG_DATA_HOME=/work/.xdg/data
export XDG_CACHE_HOME=/work/.xdg/cache
export TMPDIR=/work/.xdg/tmp
cd /work
trap 'cp -a /output/. /artifacts/' EXIT
TOOLS=/work/vendor/godot-radio-fx/tools
mkdir -p artifacts build
touch artifacts/.gdignore build/.gdignore
# Verify Godot sees the vendored copy at exactly the consumer's expected path.
test -L addons/radio_fx
test -f vendor/.gdignore
cmp addons/radio_fx/core/radio_receiver.gd vendor/godot-radio-fx/addons/radio_fx/core/radio_receiver.gd
timeout 600 godot --headless --path . --editor --import --quit 2>&1 | tee /output/consumer-import.log
python "$TOOLS/check_logs.py" /output/consumer-import.log
timeout 300 godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/unit,res://addons/radio_fx/tests,res://scenes/voice_ui/tests -gexit -glog=1 -gjunit_xml_file=/output/consumer-gut.xml 2>&1 | tee /output/consumer-gut.log
python "$TOOLS/check_logs.py" /output/consumer-gut.log
python "$TOOLS/check_junit.py" --minimum-tests=330 /output/consumer-gut.xml
# Build the complete consumer, including resources, against the symlinked addon.
timeout 300 godot --headless --path . --export-release Linux /output/consumer.x86_64 2>&1 | tee /output/consumer-export.log
python "$TOOLS/check_logs.py" /output/consumer-export.log
test -s /output/consumer.x86_64
chmod +x /output/consumer.x86_64
mkdir -p /work/.xdg/tmp/export-runtime
# Empty resource root: startup must load the embedded PCK, not source files.
timeout 30 /output/consumer.x86_64 --headless --path /work/.xdg/tmp/export-runtime --quit-after 60 2>&1 | tee /output/consumer-export-smoke.log
python "$TOOLS/check_logs.py" /output/consumer-export-smoke.log
# Existing synthetic audio integration probe exercises the two gameplay paths.
timeout 60 godot --headless --path . --script tests/integration/audio_probe.gd 2>&1 | tee /output/consumer-audio.log
python "$TOOLS/check_logs.py" /output/consumer-audio.log
mkdir -p /output/consumer-audio
cp artifacts/synthetic-*.wav /output/consumer-audio/
echo RADIO_FX_CONSUMER_PASS
