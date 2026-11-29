# SPDX-License-Identifier: MIT
extends RefCounted
## Shared, synthetic audition recipes for the UI and real-bus audio checks.

const PCM = preload("../core/radio_pcm.gd")
const Preset = preload("../core/radio_preset.gd")
const CLEAN = {"qrn": 0.0, "qrm": 0.0, "hum": 0.0, "crashes": 0.0,
	"qsb": 0.0, "heterodyne": 0.0, "agc_enabled": false, "output_gain": 0.7}
const ENTRIES = [
	{"id": "am", "title": "AM · wide voice", "source": "synthetic",
		"settings": {"mode": "AM", "signal_mode": "AM"},
		"hint": "AM passes 150–5000 Hz. BFO is unnecessary; compare with FM's narrower, softer sound."},
	{"id": "fm", "title": "FM · limited voice", "source": "synthetic",
		"settings": {"mode": "FM", "signal_mode": "FM"},
		"hint": "Narrowband FM character: 300–3400 Hz, carrier limiting and 75 µs de-emphasis. Raise QRN, then detune to hear hiss rise."},
	{"id": "ssb_usb", "title": "SSB · USB +200 Hz", "source": "tone",
		"settings": {"offset_hz": -200.0},
		"hint": "A 1000 Hz test tone becomes 1200 Hz. Zero frequency offset to restore it."},
	{"id": "ssb_lsb", "title": "SSB · LSB −200 Hz", "source": "tone",
		"settings": {"mode": "LSB", "signal_mode": "LSB", "offset_hz": -200.0},
		"hint": "The same 1000 Hz tone becomes 800 Hz on LSB. The shift is constant Hz, not pitch scaling."},
	{"id": "static", "title": "Static · empty channel", "source": "silence",
		"settings": {"qrn": 1.0},
		"hint": "There is no dry signal here. QRN alone produces broadband atmospheric hiss."},
	{"id": "fading", "title": "Fading · selective QSB", "source": "tone", "seconds": 6.0,
		"settings": {"qsb": 1.0, "qsb_rate_hz": 0.65},
		"hint": "Listen to a steady 1000 Hz tone fade. Toggle AGC to compare compensation."},
	{"id": "squelch_open", "title": "Squelch · open", "source": "silence",
		"settings": {"qrn": 1.0, "squelch_enabled": true, "signal_db": -35.0},
		"hint": "Carrier −35 dB is above the −65 dB threshold. The gate passes the static bed."},
	{"id": "squelch_closed", "title": "Squelch · closed", "source": "silence", "silent": true,
		"settings": {"qrn": 1.0, "squelch_enabled": true, "signal_db": -100.0},
		"hint": "Carrier −100 dB is below threshold. The noise fades out; raise carrier level to reopen."},
	{"id": "heterodyne", "title": "Heterodyne · 900 Hz beat", "source": "silence",
		"settings": {"offset_hz": -900.0, "heterodyne": 0.8},
		"hint": "No dry signal: the off-frequency carrier creates a 900 Hz whistle. Move offset to sweep it."},
	{"id": "cw", "title": "CW · keyed oscillator", "source": "synthetic",
		"settings": {"mode": "CW", "signal_mode": "CW"},
		"hint": "The source envelope keys a 700 Hz oscillator. Change CW oscillator to move its narrow passband."},
	{"id": "orderwire", "title": "Orderwire · failing line", "source": "synthetic", "seconds": 6.0,
		"settings": {"mode": "ORDERWIRE", "signal_mode": "ORDERWIRE", "link_quality": 25.0},
		"hint": "Seeded crackle and erasures at quality 25. Raise quality above 40; below 15 the entire line dies."},
]

static func settings(entry: Dictionary) -> Dictionary:
	var result := CLEAN.duplicate()
	result.merge(entry.settings, true)
	return result

static func preset(entry: Dictionary) -> Resource:
	var result := Preset.new()
	result.title = entry.title
	result.seed_value = 1937
	result.settings = settings(entry)
	return result

static func samples(source: String, seconds: float = 6.0, rate: int = 16000) -> PackedFloat32Array:
	if source == "synthetic":
		return PCM.synthetic(seconds, rate)
	var result := PackedFloat32Array()
	result.resize(int(seconds * rate))
	if source == "tone":
		for i in result.size():
			result[i] = 0.15 * sin(TAU * 1000.0 * i / rate)
	elif source == "two_tone":
		for i in result.size():
			result[i] = 0.06 * (sin(TAU * 600.0 * i / rate) + sin(TAU * 3000.0 * i / rate))
	return result
