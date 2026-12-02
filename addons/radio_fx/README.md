# Godot Radio FX

**Goblin Workbench · 0.1.1 · MIT · Godot 4.5 and 4.7**

Pure GDScript radio receiver effects: AM, FM audio character, USB/LSB constant-Hz
shifting, atmospheric static, selective fading, carrier squelch, heterodyne, CW
and failing orderwire. Each receiver creates and removes its own audio bus.
No editor plugin, autoload, native extension or external audio asset is required.

## Install and audition

In Godot 4.5 (4.5.1 or later) or Godot 4.7, extract the addon ZIP at your
project root. If copying from source, copy `addons/radio_fx/` and omit its
`tests/` folder. Keep the included `LICENSE` and `.gd.uid` files. Open your
project, let Godot import the files, then open
`res://addons/radio_fx/demo/demo.tscn` and press **F6**. Use **Quick audition** for eleven controlled
synthetic examples, then adjust the sliders. **Stop** stops playback. **Reset**
restores receiver defaults and restarts the procedural voice. No real recording,
microphone or network input is used. The optional WAV picker loads only a
caller-selected uncompressed 8/16-bit PCM WAV.

## Use in a scene

```gdscript
extends Node
const Receiver = preload("res://addons/radio_fx/core/radio_receiver.gd")
var radio: Node

func _ready() -> void:
    radio = Receiver.new()
    radio.parameters = {"mode": "FM", "signal_mode": "FM", "qrn": 0.1}
    radio.parameters_changed.connect(_on_radio_changed)
    add_child(radio)
    radio.play_synthetic()

func _on_radio_changed(settings: Dictionary, metrics: Dictionary) -> void:
    print(settings.mode, " intelligibility=", metrics.intelligibility)

func tune(relative_hz: float) -> void:
    radio.set_parameters({"offset_hz": relative_hz})

func silence() -> void:
    radio.stop()
```

Set `sample_rate` (default 16000), `random_seed`, `receiver_profile` and
`autoplay` before adding the node. Assigning `parameters` replaces all settings;
`set_parameters(patch)` merges changes. Dictionaries returned by `parameters`
and signals are independent snapshots. All calls belong on the scene thread.
Freeing the receiver releases its bus and playback resources.

| Mode | Band | Behavior |
| --- | --- | --- |
| USB / LSB | 300–2700 Hz | Opposite constant-Hz tuning/BFO shifts; requires matching source mode |
| AM | 150–5000 Hz | Wider voice character; no BFO requirement |
| FM | 300–3400 Hz | Carrier limiting, 75 µs de-emphasis, detuning hiss; ignores BFO |
| CW | 550–850 Hz at default pitch | Source envelope keys a 700 Hz oscillator |
| ORDERWIRE | 300–3400 Hz | Quality 15–40 produces erasures; below 15 the whole line fades away |

Common controls are `offset_hz`, `bfo_hz`, `rf_gain`, `bandwidth_hz`, `qrn`,
`qrm`, `hum`, `crashes`, `qsb`, `qsb_rate_hz`, `heterodyne`, `squelch_enabled`,
`squelch_db`, `squelch_tail_s`, `signal_db`, `link_quality` and `output_gain`.
See `core/radio_tuning.gd` for every default, range and sanitization rule.
Modes are audio approximations, not RF/IQ demodulators; FM is mono communications
character rather than a stereo broadcast simulation.

## Supply your audio

- `play_samples(mono, looping=false)` accepts `PackedFloat32Array` at `sample_rate`.
- `play_wav(wav, looping=false)` decodes/downmixes/resamples uncompressed signed
  8/16-bit `AudioStreamWAV`; compressed ADPCM/QOA are unsupported.
- `start_pcm_stream(initial_samples)` and `push_pcm(mono)` feed decoded live audio.
  The input ring holds one second; `push_pcm()` returns accepted frames.
- `stop()` cancels playback and pending completion. `clip_finished` fires after a
  nonlooping source drains; receiver static continues until `stop()`.
- `core/intercept_player.gd` adds tagged `play_file()`/`play_intercept()` and
  `intercept_started`/`intercept_ended` signals.

The caller supplies files, transport and scheduling. No input device or connection
is opened by the addon. For long captures, drain the receiver's post-limiter
`AudioEffectCapture` regularly. Master output defaults to audible playback.

The source distribution includes the full API guide, pinned container tooling,
headless GUT tests and real-bus spectral checks. `tests/` requires GUT 9.5.0 only
for development; the demo and runtime do not require it.

The existing MIT notice is preserved in `LICENSE`. Original icon and release
work are by Goblin Workbench. All demo/test audio is procedural.

**AI assistance.** Generative AI was used for the code, tests, documentation and icon. See [NOTICE.md](NOTICE.md).
