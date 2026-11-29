#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Use local rootless Podman. Remote staging is deliberately caller-owned.
set -euo pipefail
RADIO_FX_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RADIO_FX_IMAGE=${RADIO_FX_IMAGE:-localhost/godot-radio-fx-checks:4.5.1-gut9.5.0-v1}
RADIO_FX_PODMAN=(podman)
if [[ -n ${RADIO_FX_PODMAN_DIR:-} ]]; then
  mkdir -p "$RADIO_FX_PODMAN_DIR/run" "$RADIO_FX_PODMAN_DIR/tmp"
  RADIO_FX_PODMAN+=(--root "$RADIO_FX_PODMAN_DIR/storage" --runroot "$RADIO_FX_PODMAN_DIR/run" --storage-driver=overlay --events-backend=file --tmpdir "$RADIO_FX_PODMAN_DIR/tmp")
fi
RADIO_FX_ACTION=${1:-test}
case "$RADIO_FX_ACTION" in build|test|media|all|license|package) ;; *) echo 'usage: tools/checks.sh [build|test|media|all|license|package]' >&2; exit 2;; esac
if [[ $("${RADIO_FX_PODMAN[@]}" info --format '{{.Host.Security.Rootless}}') != true ]]; then
  echo 'Rootless Podman is required.' >&2
  exit 1
fi
if [[ "$RADIO_FX_ACTION" == build ]]; then
  "${RADIO_FX_PODMAN[@]}" build --layers --isolation=chroot --pull=missing -t "$RADIO_FX_IMAGE" -f "$RADIO_FX_ROOT/tools/Containerfile" "$RADIO_FX_ROOT/tools"
  exit
fi
mkdir -p "$RADIO_FX_ROOT/artifacts"
"${RADIO_FX_PODMAN[@]}" image inspect "$RADIO_FX_IMAGE" --format '{{.Id}}' > "$RADIO_FX_ROOT/artifacts/container-image.txt"
"${RADIO_FX_PODMAN[@]}" run --rm --pull=never --network=none --cap-drop=all --security-opt=no-new-privileges --security-opt label=disable \
  --tmpfs /work:rw,size=512m --tmpfs /output:rw,size=128m \
  -v "$RADIO_FX_ROOT:/input:ro" -v "$RADIO_FX_ROOT/artifacts:/artifacts:rw" \
  "$RADIO_FX_IMAGE" bash /input/tools/in_memory_checks.sh "$RADIO_FX_ACTION"
