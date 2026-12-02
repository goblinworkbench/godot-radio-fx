# Changelog

All release authorship is **Goblin Workbench**. Versions use semantic versioning.

## [0.1.1]

- Kept speech audible between orderwire dropouts and added a 28.5-second listening demo with dry voice, tuning sweeps and all six receiver modes.

## [0.1.0]

### Added

- Standalone Godot 4.5 and 4.7 addon with independent receiver buses and exported settings.
- AM, USB/LSB, CW and orderwire effects with procedural static, selective QSB,
  carrier squelch, interference, hum and heterodyne whistles.
- Narrowband FM audio character: carrier limiting, 75 µs de-emphasis and a
  tuning-dependent noise floor, with a 300–3400 Hz communications passband.
- Eleven guided demo auditions, with shared synthetic fixtures for automated audio checks.
- Decoded PCM/WAV playback, bounded live PCM streaming and tagged clip signals.
- Headless GUT tests, real AudioServer WAV captures, six passband measurements,
  effect measurements, DSP benchmarks and screenshot capture in a pinned container.
- MIT provenance audit, deterministic source and addon ZIP packaging, release metadata,
  contribution guide, demo screenshots and container CI for GitHub Actions.

### Compatibility and limitations

- Tested on Linux with Godot 4.5.1 and 4.7.2. The addon is pure GDScript.
- All modes are audio effects; they do not demodulate RF/IQ samples. FM is mono
  communications character, with no stereo multiplex or broadcast receiver model.
- Existing USB, LSB, AM, CW and orderwire defaults remain compatible. FM is opt-in.
- The addon ZIP contains runtime files and the demo. Tests and tooling are available in the source tarball.
