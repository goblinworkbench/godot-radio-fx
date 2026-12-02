#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
voice_dir=$(mktemp -d)
trap 'rm -rf -- "$voice_dir"' EXIT

speak() {
  espeak-ng -v en-us+m3 -s "${3:-170}" -w "$voice_dir/$1.wav" "$2"
}

speak relay 'Relay three, do you copy?' 155
speak fm 'Five by five.'
speak sideband 'This is relay three. Standing by.' 155
speak fading "Signal is fading. Say again, please."
speak copy 'Copy.'
speak reply 'Read you. Over.' 160
speak storm 'Storm moving in from the west.'
speak orderwire 'Relay three. Hold the line. Repeat, do you read me?' 160

"${GODOT:-godot}" --headless --path . -s tools/render_listening_demo.gd -- \
  "$voice_dir" "${1:-$PWD/docs/media/radio-fx-demo.wav}"
