# Godot Radio FX

[![CI](https://github.com/goblinworkbench/godot-radio-fx/actions/workflows/checks.yml/badge.svg?branch=main)](https://github.com/goblinworkbench/godot-radio-fx/actions/workflows/checks.yml)

**Goblin Workbench · 0.1.1 · MIT**

MIT audio receiver effects for **Godot 4.5 and 4.7** (tested on Linux with 4.5.1 and 4.7.2): USB/LSB constant-Hz shifting,
AM, narrowband FM character, CW and an orderwire telephone filter. Pure GDScript, procedural demo audio,
independent receiver buses. No native extension, autoload or editor plugin.

Open `project.godot` in Godot and press **F6** on
`addons/radio_fx/demo/demo.tscn` (or **F5** from the root project). The demo starts
its own synthetic harmonic source; choose a mode, match the source, tune the
carrier and adjust the BFO. Use **Quick audition** for eleven controlled examples, or try the clear, distant, storm and failing-line presets.
It needs no downloaded assets. An optional file picker accepts your own dry PCM WAV.

![Demo showing AM audition and receiver controls](docs/media/am.png)

![Demo showing an SSB USB audition](docs/media/ssb_usb.png)

![Demo showing a failing orderwire audition](docs/media/orderwire.png)

**AI assistance.** Generative AI was used to write the addon code, tests and
documentation and to create the icon artwork. The interactive demo uses
procedural audio. The listening demo uses synthesized speech.

```sh
godot --path .                         # interactive demo
godot --headless --path . -- --smoke-ui # exercise controls and exit
```

The demo and runtime work without GUT. Development tests use **GUT 9.5.0**, fetched
and checksum-verified only inside the test container. For a clean checkout's
complete checks using rootless Podman:

```sh
bash tools/checks.sh build
bash tools/checks.sh test              # licence, Python gates, standalone demo, GUT
bash tools/checks.sh media             # benchmark, real bus WAVs, spectra, screenshot
# Or: bash tools/checks.sh all
```

Only `build` needs network access for public dependency downloads. Test and media
containers have networking disabled. All installs and builds happen inside the
container. Engine caches and audio writes use tmpfs; evidence copies to `artifacts/`.
The pinned Linux x86_64 toolchain and runner requirements are in
[TOOLCHAIN.md](docs/TOOLCHAIN.md). [CONTRIBUTING.md](CONTRIBUTING.md) explains checks.

## Listening demo

[Play the 28.5-second WAV](docs/media/radio-fx-demo.wav).

| Time | What you hear |
| --- | --- |
| 0:00–0:02 | Dry voice reference |
| 0:02–0:04 | AM, the same line through the wide passband with light static |
| 0:04–0:07 | FM, two calls with a sweep off the carrier into hiss and back |
| 0:07–0:10 | USB, mistuned speech and a falling heterodyne whistle as the receiver locks in |
| 0:10–0:13 | LSB, the same tuning sweep with the opposite shift on speech |
| 0:13–0:16 | Selective QSB, with speech fading against a steady static bed |
| 0:16–0:19 | Squelch, two carrier bursts with a brief hiss tail after each |
| 0:19–0:21.5 | CW, “CQ” in Morse over light static |
| 0:21.5–0:24.5 | AM in a storm, with atmospheric crashes, hum and interference |
| 0:24.5–0:28.5 | Failing orderwire at quality 25, with audible speech, crackle and dropouts |

Goblin Workbench dedicates the original voice lines and listening demo WAV to the
public domain under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
Speech is generated locally with eSpeak NG. Render it again with Godot and
`espeak-ng` on your PATH using `bash tools/render_listening_demo.sh`.

## Quick audition

The **Quick audition** menu replaces all settings, restarts seeded DSP and plays
its own synthetic source. Each choice is independent of earlier edits. Start
with a moderate playback volume; **Output level** controls the final gain.
**Stop** stops audio; **Reset** restores defaults and restarts the synthetic voice.
The receiver-mode and source-mode menus remain independent for mismatch experiments.

| Audition | What to listen for / try |
| --- | --- |
| AM | Wide 150–5000 Hz voice character; BFO is unnecessary |
| FM | Limited 300–3400 Hz voice with 75 µs de-emphasis; raise QRN and detune to hear hiss rise |
| SSB USB / LSB | A 1000 Hz tone moves to 1200 / 800 Hz; zero offset to restore it |
| Static | Empty dry input; atmospheric QRN alone produces broadband hiss |
| Fading | A steady tone changes level through selective QSB; compare with AGC on |
| Squelch open / closed | The same static bed passes at −35 dB carrier and closes at −100 dB; raise carrier to reopen |
| Heterodyne | Empty dry input with a 900 Hz whistle; change offset to sweep it |
| CW | The procedural envelope keys a 700 Hz oscillator; adjust CW oscillator |
| Orderwire | Quality 25 adds seeded crackle and erasures; below 15 the whole line fades out |

All source audio is generated locally. These are dramatic audio approximations;
FM does not demodulate RF/IQ, model stereo broadcast or implement a radio transport.

## Headless audio verification

```sh
bash tools/checks.sh build
bash tools/checks.sh all
```

`all` runs the unit tests and renders **32 real AudioServer captures** as mono
PCM16 WAVs at 48 kHz. Analysis checks all six mode passbands, both SSB shifts,
static spectral flatness, QSB level variation, open/closed squelch attenuation,
a 900 Hz heterodyne and FM high-frequency de-emphasis against AM. It also checks
CW pitch, link silence/dropout and storm counters, clipping, frame counts,
generator underruns and lost capture frames. A steady tone and dry silence serve
as independent controls. The renderer uses the same recipes as Quick audition.

Evidence: `artifacts/capture_manifest.json`, `spectrum-results.json`,
`effect-measurements.png`, six `*_spectrum.png` plots, `*.wav`, GUT XML and logs.
A timing benchmark measures all six modes; it is a host-specific measurement.
The WAV renderer is also available directly in Godot 4.5.1 and 4.7.2:

```sh
godot --headless --path . -- --render-examples --output-dir=/absolute/output/path
# Inside the pinned analysis container:
python tools/analyze_captures.py /absolute/output/path
```

The analyzer requires NumPy/Matplotlib versions from the lock file, so use the
container for analysis. Builds/installations never need to run on the host.

## Install in another project

Use Godot **4.5.1 or newer in the 4.5 series**, or **Godot 4.7** (tested
with 4.7.2). Both versions support manual installation.

1. Download the addon ZIP from [GitHub Releases](https://github.com/goblinworkbench/godot-radio-fx/releases).
2. For a manual install, extract the ZIP at the root of your project so the
   scripts land in `res://addons/radio_fx/`. Keep the included `LICENSE` and
   `.gd.uid` files. From a source checkout, copy the same directory and omit
   its `tests/` subdirectory.
3. Open the project and let Godot import the files. Open
   `res://addons/radio_fx/demo/demo.tscn` and press **F6** to try the demo.
   Use the receiver script from your own scene when you're ready.

The addon needs no editor plugin activation or project settings. Its relative
preloads also allow you to relocate the addon directory under `res://`.

```gdscript
extends Node
const Receiver = preload("res://addons/radio_fx/core/radio_receiver.gd")
var radio: Node

func _ready() -> void:
    radio = Receiver.new()
    radio.parameters = {"mode": "USB", "signal_mode": "USB", "qrn": 0.15}
    radio.parameters_changed.connect(_on_receiver_changed)
    add_child(radio)
    radio.play_synthetic() # Replace with play_wav() or start_pcm_stream().

func _on_receiver_changed(settings: Dictionary, metrics: Dictionary) -> void:
    print(settings.mode, " ", metrics.intelligibility)

func update_tuning(relative_hz: float) -> void:
    radio.set_parameters({"offset_hz": relative_hz})
```

Configuration uses exported node/resource properties; notifications use signals.
Playback methods accept decoded audio and parameter patches. The host owns its
input controls, timers, transport and scheduling. No singleton or project-wide bus
layout is installed. Each receiver creates one bus on entering the tree, sends to
Master, and removes its own bus on exit, even when receiver indices move. Detaching and
reattaching a node recreates the bus and honors `autoplay` without duplicating players.

## API

| Type | Role |
| --- | --- |
| `RadioFXReceiver` (`core/radio_receiver.gd`) | Node; isolated bus and playback |
| `RadioFXInterceptPlayer` (`core/intercept_player.gd`) | Receiver subclass; tagged WAV playback |
| `RadioFXProfile` (`core/radio_profile.gd`) | Exported Resource; passband, compression and tuning tolerances |
| `RadioFXPreset` (`core/radio_preset.gd`) | Exported Resource; title, seed and full settings |
| `RadioFXTuning` (`core/radio_tuning.gd`) | Pure `sanitize`, `profile`, `metrics`; no scene required |
| `RadioFXPCM` (`core/radio_pcm.gd`) | PCM decode/resample, procedural synthesis, PCM16 WAV creation |
| `RadioFXDSP` (`core/radio_dsp.gd`) | Seeded stateful mono sample processor; filters follow on the bus |

Exported receiver properties:

| Property | Default | Use |
| --- | --- | --- |
| `parameters: Dictionary` | sanitized defaults below | Inspector/scene configuration; assigning replaces the whole configuration; getter returns a copy |
| `sample_rate: int` | `16000` | Set before adding; clamped to 12000–96000 Hz on ready |
| `random_seed: int` | `1` | Set before adding; deterministic DSP initialization |
| `autoplay: bool` | `false` | Start the procedural source on ready |
| `receiver_profile: RadioFXProfile` | `null` | Set a `RadioFXProfile` before adding; null chooses the selected mode's built-in profile |

Resource exports (duplicate a built-in `.tres` for another receiver model):

| Resource fields | Defaults / contract |
| --- | --- |
| Profile: `mode`, `low_hz`, `high_hz` | `USB`, 300, 2700; `passband(cw_pitch_hz=700, bandwidth_hz=INF) -> Vector2` computes the band |
| Profile: `tuning_width_hz`, `bfo_width_hz`, `needs_bfo` | 1500, 800, true; pure intelligibility tolerances |
| Profile: `restrict_bandwidth` | true; AM/FM/orderwire built-ins set false |
| Profile: `compressor_threshold_db`, `compressor_ratio` | −18, 3; receiver clamps to −60…0 dB and 1…20 |
| Profile: `bandwidths_hz`, `bandwidth_weights` | Interpolated weights; see the default table in `radio_profile.gd`; arrays must have matching lengths |
| Preset: `title`, `seed_value`, `settings` | `Custom receiver`, 1937, `{}`; `sanitized()` returns complete defaults plus valid settings |

All `parameters` keys (Hz and dB are relative audio-model units):

| Key | Default | Accepted values |
| --- | --- | --- |
| `mode`, `signal_mode` | `USB`, `USB` | `USB`, `LSB`, `AM`, `FM`, `CW`, `ORDERWIRE` |
| `offset_hz` | `0` | −12000…12000 |
| `bfo_hz` | `0` | −3000…3000 |
| `bfo_enabled`, `antenna_connected`, `agc_enabled` | `true` | exact booleans |
| `bandwidth_hz` | `2400` | 100…16000 |
| `rf_gain` | `4.5` | 0…10 |
| `signal_db` | `−35` | −120…0 |
| `squelch_enabled` | `false` | exact boolean |
| `squelch_db` | `−65` | −100…0 |
| `squelch_tail_s` | `0.18` | 0…2 |
| `qrn`, `qrm`, `hum`, `crashes` | `0.12`, `0.08`, `0.03`, `0.08` | 0…1 |
| `qsb`, `qsb_rate_hz` | `0.25`, `0.23` | 0…1, 0.02…2 Hz |
| `heterodyne` | `0.12` | 0…1 |
| `cw_pitch_hz` | `700` | 250…2500 |
| `link_quality` | `85` | 0…100 |
| `output_gain` | `0.7` | 0…1 |

Numeric values clamp to bounds. Wrong types, NaN and infinities fall back to
defaults; unknown keys are discarded. `parameters = {...}` replaces everything;
`set_parameters({...})` merges a partial change. Mutating a dictionary returned by
`parameters` or a signal does not update the receiver. Assign it or call the method.
Profiles are trusted configuration Resources; choose their mode consistently with
`parameters.mode`. For runtime profile edits, call `set_parameters({})` to refresh.

| Method | Result / contract |
| --- | --- |
| `set_parameters(patch)` | Merge, sanitize, update DSP/bus and emit change signal |
| `apply_preset(preset)` | Complete sanitized replacement; resets DSP and seed |
| `play_synthetic()` | Loop a six-second procedural source |
| `play_samples(mono, looping=false) -> bool` | Mono `PackedFloat32Array` at `sample_rate`; requires receiver in tree |
| `play_wav(wav, looping=false) -> bool` | Uncompressed signed 8/16-bit `AudioStreamWAV`; downmix/resample synchronously |
| `start_pcm_stream(initial_samples=[])` | Begin a decoded live stream; one-second bounded input ring |
| `push_pcm(mono) -> int` | Accepted frames; excess drops; returns 0 while stopped |
| `stop()` / `is_playing() -> bool` | Cancel playback/queued finish notification; query generator activity |
| `metrics() -> Dictionary` | `intelligibility`, `carrier`, `shift_hz`, `tuning`, `bfo` |
| `play_filter_probe(mono) -> bool` | Measurement helper; bypass RF DSP, retain real bus effects |
| `play_intercept(wav, settings={}, tag="intercept", looping=false) -> bool` | Subclass: play WAV with settings patch and tag; null rejected |
| `play_file(path, settings={}, tag="intercept", looping=false) -> bool` | Subclass: synchronous PCM WAV file load; path chosen by caller |

| Signal / diagnostic | Meaning |
| --- | --- |
| `parameters_changed(parameters, metrics)` | Sanitized independent snapshots after changes and on ready |
| `clip_finished` | Once after a nonlooping clip's dry audio drains (approximate 200 ms tail); static continues until `stop()` |
| `intercept_started(tag)`, `intercept_ended(tag)` | Subclass: successful start / natural finish; stop/replacement cancels pending finish |
| `capture: AudioEffectCapture` | Post-limiter stereo frames at AudioServer mix rate; drain for long captures |
| `bus_name: StringName` | This receiver's bus after ready; look up index each time |
| `dropped_pcm_frames`, `starved_pcm_frames` | Live-stream diagnostics; reset on `start_pcm_stream()` |

All receiver API calls belong on the scene thread. Marshal packets to it from
worker threads. Feed mono frames at `sample_rate`; no microphone, packets or file
recording are opened by the receiver. Starvation supplies dry silence while RF
static continues. Prepare long WAVs with `RadioFXPCM.decode(wav, 16000)` during a
loading phase; compression must be disabled. Generator underruns differ from the
input-ring starvation counter. See [integration notes](docs/INTEGRATION.md).

## Signal chain

```text
signed PCM WAV / mono frames / procedural source
    │ decode → downmix → resample (when needed)
    ▼
seeded DSP: QSB → constant-Hz SSB shift / AM / FM de-emphasis / CW envelope
    → RF gain & saturation → intelligibility mix + QRN/QRM/hum/crashes
    → AGC → carrier squelch with hold tail
    (ORDERWIRE instead uses quality, saturation, crackle and erasures)
    ▼
AudioStreamGenerator → private AudioServer bus
    → high-pass ×4 → low-pass ×4 → compressor → limiter → capture → Master
```

| Mode | Default audio band | Behavior |
| --- | --- | --- |
| USB / LSB | 300–2700 Hz | Opposite signs of constant-Hz tuning/BFO error |
| AM | 150–5000 Hz | Wider voice character; no BFO requirement for intelligibility |
| FM | 300–3400 Hz | Carrier limiting above the noise floor, 75 µs de-emphasis, smooth hiss increase with detuning; ignores BFO |
| CW | 550–850 Hz | Envelope-keyed oscillator at 700 Hz; follows pitch ±150 Hz |
| ORDERWIRE | 300–3400 Hz | Quality above 40 adds noise; 15–40 adds seeded 0.2–1.5 s erasures; below 15 fades the entire link to silence |

The 63-tap Hilbert shifter translates every component by the same Hz offset; it
is not pitch scaling. Raising the receiver/LO frequency lowers USB audio and
raises LSB audio. Image rejection is limited near DC. Four explicit two-pole
Butterworth sections give each band edge eighth-order (48 dB/octave) rolloff;
cutoffs are not brick walls. The compressor and limiter follow filtering.

The pure intelligibility model multiplies antenna, matching mode, BFO, tuning,
bandwidth and RF gain weights. Carrier ignores BFO and demodulation mode. USB defaults
use `max(0, 1-abs(offset_hz)/1500)`, `max(0, 1-abs(bfo_hz)/800)` and
`exp(-((rf_gain-4.5)/3)^2)`. Equal and opposite errors can cancel audible shift
without restoring carrier alignment. These are dramatic audio approximations,
not RF/IF propagation or codec simulations. The host chooses relative targets
and any success threshold. Absolute station frequencies are never stored.

## Licence and provenance

The runtime, demo, tests, tooling and docs are MIT. The existing MIT notice is
preserved verbatim in both root and addon `LICENSE`. The complete per-file
[licence audit](docs/LICENSE_AUDIT.md) and [source hashes](docs/provenance.json)
record reviewed origins. The interactive demo and test fixtures use procedural
audio. The CC0 listening demo is included with the source.
Release authorship and original artwork are credited in the addon [notice](addons/radio_fx/NOTICE.md).

[GitHub Actions](.github/workflows/checks.yml) uses the same container
commands as the local checks. The compatibility checks run on Linux x86_64.

## Packaging

[CHANGELOG.md](CHANGELOG.md) records version 0.1.1. The
[Asset Store submission guide](docs/ASSET_STORE.md) and
[listing fields](asset-store.json) describe the release.

```sh
bash tools/checks.sh package  # deterministic source tar.gz and installable addon ZIP
```

The addon ZIP and provider archives exclude development tests. The source
tarball includes the demo project, tests and tooling. Both packages exclude GUT,
engine state and Git metadata. See [CONTRIBUTING.md](CONTRIBUTING.md).
