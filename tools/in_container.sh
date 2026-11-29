#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
RADIO_FX_ACTION=${1:-test}
python tools/check_license.py
python tools/check_metadata.py
for script in tools/*.sh; do bash -n "$script"; done
python -m compileall -q tools
if [[ "$RADIO_FX_ACTION" == license ]]; then exit; fi
if [[ "$RADIO_FX_ACTION" == package ]]; then
  RADIO_FX_VERSION=$(python -c 'import json; print(json.load(open("asset-store.json"))["version"])')
  python tools/package_release.py --version "$RADIO_FX_VERSION" --output "/output/godot-radio-fx-$RADIO_FX_VERSION.tar.gz"
  python tools/package_release.py --version "$RADIO_FX_VERSION" --format addon --output "/output/godot-radio-fx-$RADIO_FX_VERSION-addon.zip"
  python tools/check_packages.py /output
  cd /output
  sha256sum "godot-radio-fx-$RADIO_FX_VERSION.tar.gz" "godot-radio-fx-$RADIO_FX_VERSION-addon.zip" > SHA256SUMS
  echo RADIO_FX_PACKAGE_PASS
  exit
fi
# Runtime/demo must work without the development test framework.
timeout 300 godot --headless --path /work --editor --import --quit 2>&1 | tee /output/standalone-import.log
if [[ -f addons/radio_fx/icon.svg.import ]]; then
  cp addons/radio_fx/icon.svg.import /output/icon.svg.import
fi
python tools/check_logs.py /output/standalone-import.log
timeout 30 godot --headless --path /work -- --smoke-ui 2>&1 | tee /output/standalone-smoke.log
python tools/check_logs.py --require=RADIO_FX_UI_SMOKE_OK /output/standalone-smoke.log
echo RADIO_FX_STANDALONE_PASS
if [[ "$RADIO_FX_ACTION" == test || "$RADIO_FX_ACTION" == all ]]; then
  python tools/check_portability.py | tee /output/portability.log
  timeout 30 godot --headless --path /work -s tools/check_examples.gd 2>&1 | tee /output/doc-examples.log
  python tools/check_logs.py --require=RADIO_FX_DOC_EXAMPLES_PASS /output/doc-examples.log
  python -m unittest discover -s tools/tests -v 2>&1 | tee /output/tool-tests.log
  cp -a /opt/radio-fx-gut/Gut-9.5.0/addons/gut /work/addons/gut
  godot --version | tee /output/engine-version.txt
  python -m pip freeze > /output/python-packages.txt
  dpkg-query -W > /output/debian-packages.txt
  timeout 300 godot --headless --path /work --editor --import --quit 2>&1 | tee /output/import.log
  python tools/check_logs.py /output/import.log
  timeout 180 godot --headless --path /work -s addons/gut/gut_cmdln.gd -gdir=res://addons/radio_fx/tests -gexit -glog=1 -gjunit_xml_file=/output/gut-results.xml 2>&1 | tee /output/gut.log
  python tools/check_logs.py /output/gut.log
  python tools/check_junit.py --minimum-tests=96 /output/gut-results.xml
fi
if [[ "$RADIO_FX_ACTION" == media || "$RADIO_FX_ACTION" == all ]]; then
  timeout 90 godot --headless --path /work -s tools/benchmark.gd 2>&1 | tee /output/benchmark.log
  python tools/check_logs.py --require=RADIO_FX_BENCHMARK_PASS /output/benchmark.log
  timeout 240 godot --headless --path /work -- --render-examples --output-dir=/output 2>&1 | tee /output/render.log
  python tools/check_logs.py --require=RADIO_FX_RENDER_DONE /output/render.log
  python tools/analyze_captures.py /output | tee /output/analysis.log
  timeout 30 godot --headless --path /work -s tools/render_icon.gd 2>&1 | tee /output/icon.log
  python tools/check_logs.py --require=RADIO_FX_ICON_PASS /output/icon.log
  LIBGL_ALWAYS_SOFTWARE=1 timeout 30 xvfb-run -a -s '-screen 0 1280x1000x24' godot --path /work --audio-driver Dummy --rendering-method gl_compatibility -- --screenshot --screenshot-path=/output/radio_fx_demo.png 2>&1 | tee /output/screenshot.log
  python tools/check_logs.py --require=RADIO_FX_SCREENSHOT /output/screenshot.log
fi
printf 'RADIO_FX_CHECKS_PASS action=%s\n' "$RADIO_FX_ACTION"
