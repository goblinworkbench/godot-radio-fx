# SPDX-License-Identifier: MIT
class_name RadioFXTuning
extends RefCounted
## Pure, deterministic puzzle math. No AudioServer or scene dependencies.

const Profile = preload("radio_profile.gd")
const PROFILES = {
	"USB": "usb.tres", "LSB": "lsb.tres", "AM": "am.tres", "FM": "fm.tres", "CW": "cw.tres", "ORDERWIRE": "orderwire.tres",
}
const DEFAULTS = {
	"mode": "USB", "signal_mode": "USB", "offset_hz": 0.0, "bfo_hz": 0.0,
	"bfo_enabled": true, "antenna_connected": true, "bandwidth_hz": 2400.0,
	"rf_gain": 4.5, "agc_enabled": true, "signal_db": -35.0,
	"squelch_enabled": false, "squelch_db": -65.0, "squelch_tail_s": 0.18,
	"qrn": 0.12, "qrm": 0.08, "hum": 0.03, "crashes": 0.08,
	"qsb": 0.25, "qsb_rate_hz": 0.23, "heterodyne": 0.12,
	"cw_pitch_hz": 700.0, "link_quality": 85.0, "output_gain": 0.7,
}
const LIMITS = {
	"offset_hz": Vector2(-12000, 12000), "bfo_hz": Vector2(-3000, 3000),
	"bandwidth_hz": Vector2(100, 16000), "rf_gain": Vector2(0, 10),
	"signal_db": Vector2(-120, 0), "squelch_db": Vector2(-100, 0),
	"squelch_tail_s": Vector2(0, 2), "qrn": Vector2(0, 1), "qrm": Vector2(0, 1),
	"hum": Vector2(0, 1), "crashes": Vector2(0, 1), "qsb": Vector2(0, 1),
	"qsb_rate_hz": Vector2(0.02, 2), "heterodyne": Vector2(0, 1),
	"cw_pitch_hz": Vector2(250, 2500), "link_quality": Vector2(0, 100),
	"output_gain": Vector2(0, 1),
}

static func sanitize(raw: Dictionary) -> Dictionary:
	var p := DEFAULTS.duplicate()
	for key in DEFAULTS:
		if not raw.has(key):
			continue
		if LIMITS.has(key):
			var v: Variant = raw[key]
			if (v is float or v is int) and is_finite(float(v)):
				p[key] = clampf(float(v), LIMITS[key].x, LIMITS[key].y)
		elif DEFAULTS[key] is bool:
			if raw[key] is bool:
				p[key] = raw[key]
		elif raw[key] is String and PROFILES.has(raw[key]):
			p[key] = raw[key]
	return p

static func profile(mode: String) -> Resource:
	var selected := mode if PROFILES.has(mode) else "USB"
	# Load after compilation; the caller owns the resource's lifetime. Godot's
	# resource cache reuses profiles while a receiver holds them, without static vars.
	var path: String = Profile.resource_path.get_base_dir().path_join("../data/" + PROFILES[selected]).simplify_path()
	return load(path)

static func metrics(raw: Dictionary, custom_profile: Resource = null) -> Dictionary:
	var p := sanitize(raw)
	var spec: Resource = profile(p.mode) if custom_profile == null else custom_profile
	if p.mode == "ORDERWIRE":
		# Keep speech present on a failing line; it fades out near the dead-link threshold.
		var voice := sqrt(clampf((p.link_quality - 15.0) / 65.0, 0.0, 1.0))
		return {"intelligibility": voice, "carrier": voice, "shift_hz": 0.0, "tuning": 1.0, "bfo": 1.0}
	var tune := clampf(1.0 - absf(p.offset_hz) / maxf(1.0, spec.tuning_width_hz), 0.0, 1.0)
	var bfo := 1.0
	if spec.needs_bfo:
		bfo = clampf(1.0 - absf(p.bfo_hz) / maxf(1.0, spec.bfo_width_hz), 0.0, 1.0) if p.bfo_enabled else 0.0
	var mode_factor := 1.0 if p.mode == p.signal_mode else 0.0
	# CW has no dry speech: its local oscillator is separately keyed by the input envelope.
	var rf := exp(-pow((p.rf_gain - 4.5) / 3.0, 2.0))
	var antenna := 1.0 if p.antenna_connected else 0.0
	var intelligibility: float = antenna * tune * bfo * spec.bandwidth_weight(p.bandwidth_hz) * rf * mode_factor
	# Positive receiver LO error lowers USB audio: (carrier + audio) - LO.
	# LSB uses the opposite difference; CW's tone control uses positive audio Hz.
	var sideband := 1.0 if p.mode == "LSB" or p.mode == "CW" else -1.0
	var shift: float = 0.0 if p.mode == "FM" else sideband * (p.offset_hz + p.bfo_hz)
	return {"intelligibility": clampf(intelligibility, 0, 1), "carrier": antenna * tune,
		"shift_hz": shift, "tuning": tune, "bfo": bfo}
