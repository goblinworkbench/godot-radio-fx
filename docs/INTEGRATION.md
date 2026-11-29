# Consuming the addon

The smallest installation is a directory copy of `addons/radio_fx/`, including
its MIT `LICENSE`. Keep the path if the host has explicit preloads there. No
project settings, signal wiring or bus-layout changes are applied automatically.
Add receiver nodes before playing audio. Free them to remove their private buses.
Do not route their output back into themselves. Master processing follows them.

For a version-controlled subtree or submodule, vendor the **whole standalone
repository** under `vendor/godot-radio-fx`, pin a reviewed commit, and put an empty
`vendor/.gdignore` in the host repository. Then expose its runtime directory as
`addons/radio_fx` with a relative directory symlink:

```sh
# After vendoring a reviewed revision, with the old addon path removed:
ln -s ../vendor/godot-radio-fx/addons/radio_fx addons/radio_fx
```

This layout keeps Godot from registering duplicate global classes from the
vendor project's demo/test root. Godot imports only the exposed runtime addon.
Do not add the whole standalone repo directly at `addons/radio_fx`: the runtime
itself lives one directory level below the standalone root. On platforms where
symlinks are unavailable, copy the vendored `addons/radio_fx/` contents into the
host path at update time, and track which vendored revision supplied them.

A dry run can reproduce the directory layout without Git metadata writes or
changing the source. From the standalone root, choose a new scratch destination:

```sh
python3 tools/stage_consumer.py --source /path/to/consumer \
  --destination /path/to/new/scratch/consumer-copy
```

The script refuses existing destinations, overlapping paths and source symlinks.
It checks the release inventory before copying. The source is only read; `.git`,
engine caches and old output are excluded. The vendored standalone tree contains
only audited files. This is a filesystem-equivalent rehearsal of the vendored
layout; it does not claim an actual subtree merge or submodule checkout.

Optional Linux consumer build verification uses the pinned official Godot 4.5.1
export template image:

```sh
bash tools/checks.sh build
podman build -t localhost/godot-radio-fx-consumer:4.5.1-v1 \
  -f tools/Consumer.Containerfile tools
mkdir -p /path/to/scratch/consumer-output
podman run --rm --network=none --cap-drop=all \
  --security-opt=no-new-privileges --security-opt label=disable \
  --tmpfs /work:rw,size=1536m --tmpfs /output:rw,size=512m \
  -v /path/to/new/scratch/consumer-copy:/input:ro \
  -v /path/to/scratch/consumer-output:/artifacts:rw \
  localhost/godot-radio-fx-consumer:4.5.1-v1 \
  bash /input/vendor/godot-radio-fx/tools/consumer_checks.sh
```

`consumer_checks.sh` is an optional fixture-specific rehearsal: it expects GUT
suites under `tests/unit`, this addon's tests and `scenes/voice_ui/tests`, a Linux
export preset, and `tests/integration/audio_probe.gd`. Adapt these paths to other
projects. It imports, runs all three suites, exports Linux, starts the exported binary
from an empty resource root, and runs the synthetic audio integration probe. The source fixture is never modified. Live network,
voice input, external messaging, device access and service changes are unnecessary.

For live PCM transport, call `start_pcm_stream()` once, then `push_pcm()` on the
scene thread. Input is mono at the receiver's `sample_rate`; queue overflow drops
excess frames, starvation supplies dry silence. The host handles decoding, packet
jitter, replication, capture permissions and any recording policy. No transport
is included here. `dropped_pcm_frames` and `starved_pcm_frames` reset on start.

A nonlooping clip emits `clip_finished` after an approximate queue/FIR drain
period. Receiver static continues afterward; call `stop()` for complete silence.
Stopping/replacing audio cancels pending finish notifications. Disconnect host
signals or free the receiver when the surrounding scene closes.
