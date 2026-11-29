#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Measure actual Godot AudioEffectCapture WAVs; produce reviewable spectrum PNGs.

No replacement DSP here: FFT analysis only. Requires the pinned container wheels.
"""
from __future__ import annotations

import json
from pathlib import Path
import sys
import wave

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


MODES = {"USB": (300, 2700), "LSB": (300, 2700), "AM": (150, 5000),
         "FM": (300, 3400), "CW": (550, 850), "ORDERWIRE": (300, 3400)}
EFFECTS = {"am", "fm", "ssb_usb", "ssb_lsb", "static", "fading", "squelch_open",
           "squelch_closed", "heterodyne", "cw", "orderwire", "reference", "silence"}
EXPECTED_FILES = ({"reference_probe.wav", "usb_detuned.wav", "usb_qsb_agc.wav",
                   "orderwire_failing.wav", "orderwire_dead.wav", "am_response.wav", "fm_response.wav"}
                  | {f"{mode.lower()}_{kind}.wav" for mode in MODES for kind in ["probe", "example"]}
                  | {f"effect_{name}.wav" for name in EFFECTS})


def require(condition: bool, message: object) -> None:
    if not condition:
        raise ValueError(str(message))


def read_wav(path: Path) -> tuple[int, np.ndarray]:
    with wave.open(str(path), "rb") as wav:
        require(wav.getsampwidth() == 2, f"expected PCM16: {path}")
        require(wav.getnchannels() == 1, f"expected mono capture: {path}")
        rate = wav.getframerate()
        raw = wav.readframes(wav.getnframes())
        require(len(raw) == wav.getnframes() * 2, f"truncated WAV payload: {path}")
        data = np.frombuffer(raw, dtype="<i2")
        data = data.reshape(-1, wav.getnchannels()).mean(axis=1) / 32768.0
    require(data.size > 0 and np.isfinite(data).all(), path)
    return rate, data


def psd(data: np.ndarray, rate: int) -> tuple[np.ndarray, np.ndarray]:
    """Welch estimate: 8192-point Hann windows, 50% overlap, no SciPy dependency."""
    size = 8192
    require(rate > 0 and data.size >= size, "PSD needs at least 8192 frames and a positive rate")
    require(np.isfinite(data).all(), "PSD input must be finite")
    window = np.hanning(size)
    frames = np.lib.stride_tricks.sliding_window_view(data, size)[::size // 2]
    spectrum = np.fft.rfft((frames - frames.mean(axis=1, keepdims=True)) * window)
    power = np.mean(np.abs(spectrum) ** 2, axis=0) / np.sum(window ** 2)
    return np.fft.rfftfreq(size, 1.0 / rate), power


def rms(data: np.ndarray) -> float:
    return float(np.sqrt(np.mean(data ** 2)))


def tone_fraction(data: np.ndarray, rate: int, hz: float) -> tuple[float, float]:
    frequency, power = psd(data, rate)
    band = np.abs(frequency - hz) <= 18
    total = float(np.sum(power))
    require(total > 0, "tone measurement is silent")
    return float(frequency[np.argmax(power)]), float(np.sum(power[band]) / total)


def analyze_effects(directory: Path) -> list[dict]:
    """Measure audible behavior independently of renderer booleans/counters."""
    results = []

    def check(name: str, passed: bool, **measurements) -> None:
        result = {"effect": name, **measurements, "pass": bool(passed)}
        results.append(result)
        print("EFFECT " + json.dumps(result, sort_keys=True))

    for side, expected in [("usb", 1200), ("lsb", 800)]:
        rate, data = read_wav(directory / f"effect_ssb_{side}.wav")
        peak, fraction = tone_fraction(data, rate, expected)
        check("ssb_" + side, abs(peak - expected) < 8 and fraction > 0.95,
              peak_hz=peak, expected_hz=expected, tone_fraction=fraction)

    rate, static = read_wav(directory / "effect_static.wav")
    frequency, power = psd(static, rate)
    middle = power[(frequency >= 600) & (frequency <= 2000)]
    flatness = float(np.exp(np.mean(np.log(np.maximum(middle, 1e-30)))) / np.mean(middle))
    check("static", rms(static) > 0.005 and flatness > 0.6, rms=rms(static), spectral_flatness=flatness)

    rate, reference = read_wav(directory / "effect_reference.wav")
    _, fading = read_wav(directory / "effect_fading.wav")
    def block_rms(data):
        size = int(rate * 0.1)
        return np.sqrt(np.mean(data[:data.size // size * size].reshape(-1, size) ** 2, axis=1))
    clean_blocks, fade_blocks = block_rms(reference), block_rms(fading)
    clean_ratio = float(np.max(clean_blocks) / max(float(np.min(clean_blocks)), 1e-12))
    fade_ratio = float(np.max(fade_blocks) / max(float(np.min(fade_blocks)), 1e-12))
    check("fading", clean_ratio < 1.15 and fade_ratio > 2.0 and rms(fading) < rms(reference),
          reference_max_min=clean_ratio, fading_max_min=fade_ratio)

    rate, opened = read_wav(directory / "effect_squelch_open.wav")
    _, closed = read_wav(directory / "effect_squelch_closed.wav")
    open_rms, closed_rms = rms(opened), rms(closed[int(rate * 0.5):])
    # Zero PCM16 samples give a quantization bound, not infinite rejection.
    attenuation = float(20 * np.log10(max(closed_rms, 1 / 32768) / max(open_rms, 1e-12)))
    check("squelch", open_rms > 0.005 and closed_rms < 1e-4 and attenuation < -40,
          open_rms=open_rms, closed_rms=closed_rms, attenuation_db_upper_bound=attenuation)

    rate, beat = read_wav(directory / "effect_heterodyne.wav")
    _, silence = read_wav(directory / "effect_silence.wav")
    peak, fraction = tone_fraction(beat, rate, 900)
    check("heterodyne", abs(peak - 900) < 8 and fraction > 0.98 and rms(silence) < 1e-5,
          peak_hz=peak, expected_hz=900, tone_fraction=fraction, off_rms=rms(silence))

    # Two equal-amplitude dry tones distinguish FM de-emphasis from AM. The
    # bus responses are intentionally included: this tests the released sound.
    ratios = {}
    for mode in ["am", "fm"]:
        rate, data = read_wav(directory / f"{mode}_response.wav")
        frequency, power = psd(data, rate)
        low = float(np.sum(power[np.abs(frequency - 600) <= 18]))
        high = float(np.sum(power[np.abs(frequency - 3000) <= 18]))
        require(low > 0 and high > 0, "missing two-tone response")
        ratios[mode] = 10 * np.log10(high / low)
    emphasis_db = float(ratios["fm"] - ratios["am"])
    check("fm_deemphasis", -8 < emphasis_db < -2,
          fm_minus_am_high_low_db=emphasis_db, expected_db_range=[-8, -2])

    # A waveform overview helps reviewers hear/see the same controlled cases.
    fig, axes = plt.subplots(3, 1, figsize=(9, 6), constrained_layout=True)
    axes[0].plot(np.arange(fade_blocks.size) * 0.1, fade_blocks, color="#38836b")
    axes[0].axhline(float(np.mean(clean_blocks)), color="#aa8336", ls="--", label="unfaded reference")
    axes[0].set(xlabel="Seconds", ylabel="100 ms RMS", title="Selective fading · AGC off")
    axes[0].legend()
    axes[1].bar(["Open", "Closed"], [open_rms, closed_rms], color=["#38836b", "#aa8336"])
    axes[1].set(ylabel="RMS", title="Carrier squelch · identical static source")
    frequency, power = psd(beat, rate)
    axes[2].plot(frequency, 10 * np.log10(np.maximum(power, 1e-15)), color="#38836b")
    axes[2].set(xlim=(300, 1800), xlabel="Frequency (Hz)", ylabel="Power (dB)", title="Heterodyne · 900 Hz beat")
    fig.savefig(directory / "effect-measurements.png", dpi=150)
    plt.close(fig)
    return results


def validate_captures(directory: Path) -> dict:
    manifest = json.loads((directory / "capture_manifest.json").read_text())
    require(manifest["godot"].split("-")[0] in {"4.5.1", "4.7.2"}, manifest["godot"])
    captures = manifest["captures"]
    names = [entry["file"] for entry in captures]
    require(len(names) == len(set(names)), "duplicate captures")
    require(set(names) == EXPECTED_FILES, f"capture inventory mismatch: {set(names) ^ EXPECTED_FILES}")
    for entry in captures:
        require(entry["ok"], entry)
        name = entry["file"]
        require(entry["probe"] == name.endswith("_probe.wav"), f"wrong probe classification: {name}")
        prefix = name.split("_", 1)[0].upper()
        if prefix in MODES and name.endswith(("_probe.wav", "_example.wav")):
            require(entry["parameters"]["mode"] == prefix, f"wrong mode for {name}")
        require(entry["generator_skips"] == 0 and entry["discarded_capture_frames"] == 0, entry)
        rate, data = read_wav(directory / entry["file"])
        require(data.size == entry["frames"] == int(entry["seconds"] * rate), entry["file"])
        require(rate == manifest["mix_rate"] == 48000, "expected 48000 Hz AudioServer captures")
        require(np.max(np.abs(data)) < 0.995, f"clipping: {entry['file']}")
        require(abs(float(np.max(np.abs(data))) - entry["peak"]) < 2 / 32768,
                f"manifest peak differs from waveform: {entry['file']}")
        if entry["silent"]:
            require(rms(data[int(rate * 0.5):]) < 1e-4, f"expected silence: {entry['file']}")
        else:
            require(rms(data) > 1e-5, f"unexpected silence: {entry['file']}")
    return manifest


def main(directory: Path) -> None:
    manifest = validate_captures(directory)
    captures = manifest["captures"]
    version = manifest["godot"].split("-")[0]
    reference_rate, reference_data = read_wav(directory / "reference_probe.wav")
    frequency, reference_power = psd(reference_data, reference_rate)
    results = []
    plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 11})
    for entry in captures:
        if not entry["probe"] or entry["file"] == "reference_probe.wav":
            continue
        rate, data = read_wav(directory / entry["file"])
        _, power = psd(data, rate)
        lo, hi = MODES[entry["parameters"]["mode"]]
        require((entry["expected_low_hz"], entry["expected_high_hz"]) == (lo, hi), "unexpected passband")
        transfer = power / np.maximum(reference_power, 1e-14)
        middle = (frequency >= lo + (hi - lo) * 0.3) & (frequency <= lo + (hi - lo) * 0.7)
        baseline = float(np.mean(transfer[middle]))
        low_stop = (frequency >= lo * 0.35) & (frequency <= lo * 0.6)
        high_stop = (frequency >= hi * 1.5) & (frequency <= min(hi * 1.9, 7900))
        low_db = float(10 * np.log10(np.mean(transfer[low_stop]) / baseline))
        high_db = float(10 * np.log10(np.mean(transfer[high_stop]) / baseline))
        measured = {"mode": entry["parameters"]["mode"], "nominal_band_hz": [lo, hi],
                    "low_stop_db": round(low_db, 2), "high_stop_db": round(high_db, 2),
                    "required_max_db": -18, "pass": low_db < -18 and high_db < -18}
        results.append(measured)
        print(f"BAND {measured['mode']} {lo:g}–{hi:g} Hz low={low_db:.2f} dB high={high_db:.2f} dB pass={measured['pass']}")

        fig, ax = plt.subplots(figsize=(9, 3.2), constrained_layout=True)
        fig.patch.set_facecolor("#101c22")
        ax.set_facecolor("#101c22")
        visible = (frequency >= 35) & (frequency <= 7900)
        db = 10 * np.log10(np.maximum(transfer / baseline, 1e-10))
        ax.semilogx(frequency[visible], db[visible], color="#8bd6bc", lw=1.0)
        ax.axvspan(lo, hi, color="#e8c783", alpha=0.12)
        for edge in [lo, hi]:
            ax.axvline(edge, color="#e8c783", ls="--", lw=1)
        ax.set(xlim=(35, 7900), ylim=(-85, 12), xlabel="Frequency (Hz)", ylabel="Relative transfer (dB)",
               title=f"{measured['mode']}  /  {lo:g}–{hi:g} Hz   ·   Godot {version} bus capture")
        ax.text(0.02, 0.06, f"Stopbands: {low_db:.1f} / {high_db:.1f} dB   |   eighth-order Butterworth edges", transform=ax.transAxes, color="#e8c783", fontsize=9)
        ax.grid(alpha=0.16)
        ax.tick_params(colors="#c6d1d7")
        for item in [ax.xaxis.label, ax.yaxis.label, ax.title]:
            item.set_color("#e1e8ec")
        for spine in ax.spines.values():
            spine.set_edgecolor("#52636c")
        fig.savefig(directory / entry["file"].replace("_probe.wav", "_spectrum.png"), dpi=150)
        plt.close(fig)

    dead_rate, dead = read_wav(directory / "orderwire_dead.wav")
    dead_rms = float(np.sqrt(np.mean(dead[int(dead_rate * 0.5):] ** 2)))
    failing = next(item for item in captures if item["file"] == "orderwire_failing.wav")
    qsb = next(item for item in captures if item["file"] == "usb_qsb_agc.wav")
    cw_rate, cw_data = read_wav(directory / "cw_example.wav")
    cw_frequency, cw_power = psd(cw_data, cw_rate)
    cw_peak_hz = float(cw_frequency[np.argmax(cw_power)])
    require(abs(cw_peak_hz - 700) < 12, f"CW BFO peak {cw_peak_hz} Hz; expected 700 Hz")
    require(failing["dropouts"] > 0, "failing link did not actually drop out")
    require(qsb["crashes"] > 0, "storm capture did not contain crashes")
    require(dead_rms < 1e-4, f"dead link RMS {dead_rms}")
    require(len(results) == len(MODES), "missing mode spectra")
    effects = analyze_effects(directory)
    report = {"bands": results, "dead_link_rms": dead_rms, "cw_peak_hz": cw_peak_hz, "capture_count": len(captures),
              "effects": effects, "all_pass": all(item["pass"] for item in results) and all(item["pass"] for item in effects)}
    (directory / "spectrum-results.json").write_text(json.dumps(report, indent=2) + "\n")
    require(report["all_pass"], report)
    print(f"RADIO_FX_ANALYSIS_PASS modes={len(results)} effects={len(effects)} captures={len(captures)} dead_rms={dead_rms:.8f} cw_peak={cw_peak_hz:.2f}Hz")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
