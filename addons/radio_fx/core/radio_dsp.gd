# SPDX-License-Identifier: MIT
class_name RadioFXDSP
extends RefCounted
## Stateful, seeded sample processor. Audio bus filters follow this generator.
## Pure GDScript: no native extension, microphone, networking, or asset dependency.

const Tuning = preload("radio_tuning.gd")
const HILBERT_TAPS := 63
var rate: float
var parameters: Dictionary
var measurement: Dictionary
var active_profile: Resource
var rng := RandomNumberGenerator.new()
var time_s := 0.0
var agc_gain := 1.0
var gate := 1.0
var dropout_remaining := 0.0
var dropout_count := 0
var crash_count := 0
var _delay := PackedFloat32Array()
var _hilbert := PackedFloat32Array()
var _cursor := 0
var _phase := 0.0
var _beat_phase := 0.0
var _envelope := 0.03
var _tail := 0.0
var _crash := 0.0
var _crackle := 0.0
var _low := 0.0
var _mid := 0.0
var _cw_envelope := 0.0
var _fm_deemphasis := 0.0
var _fm_alpha: float
var _a_low: float
var _a_mid: float
var _attack: float
var _release: float
var _gate_open: float
var _gate_close: float

func _init(sample_rate: int = 16000, random_seed: int = 1) -> void:
	rate = float(clampi(sample_rate, 12000, 96000))
	rng.seed = random_seed
	_delay.resize(HILBERT_TAPS)
	_hilbert.resize(HILBERT_TAPS)
	for i in HILBERT_TAPS:
		var k := i - HILBERT_TAPS / 2
		if k != 0 and absi(k) % 2 == 1:
			_hilbert[i] = 2.0 / (PI * k) * (0.54 - 0.46 * cos(TAU * i / (HILBERT_TAPS - 1)))
	_a_low = 1.0 - exp(-TAU * 650.0 / rate)
	_a_mid = 1.0 - exp(-TAU * 1550.0 / rate)
	_attack = 1.0 - exp(-1.0 / (0.008 * rate))
	_release = 1.0 - exp(-1.0 / (0.35 * rate))
	_gate_open = 1.0 - exp(-1.0 / (0.008 * rate))
	_gate_close = 1.0 - exp(-1.0 / (0.035 * rate))
	_fm_alpha = 1.0 - exp(-1.0 / (0.000075 * rate))
	configure({})

func configure(raw: Dictionary, custom_profile: Resource = null) -> void:
	parameters = Tuning.sanitize(raw)
	active_profile = Tuning.profile(parameters.mode) if custom_profile == null else custom_profile
	measurement = Tuning.metrics(parameters, active_profile)

func process_buffer(input: PackedFloat32Array) -> PackedVector2Array:
	var output := PackedVector2Array()
	output.resize(input.size())
	for i in input.size():
		var v := process_sample(input[i])
		output[i] = Vector2(v, v)
	return output

func process_sample(dry: float) -> float:
	if not is_finite(dry):
		dry = 0.0
	dry = clampf(dry, -1.0, 1.0)
	var p := parameters
	var dt := 1.0 / rate
	time_s += dt
	var noise := rng.randf_range(-1.0, 1.0)
	if p.mode == "ORDERWIRE":
		return _telephone(dry, noise, dt)
	# Three differently fading audio regions approximate selective multipath QSB.
	_low += _a_low * (dry - _low)
	_mid += _a_mid * (dry - _mid)
	var qsb_phase: float = time_s * TAU * p.qsb_rate_hz
	var fading: float = _low * (1.0 - p.qsb * (0.5 + 0.5 * sin(qsb_phase)))
	fading += (_mid - _low) * (1.0 - p.qsb * (0.5 + 0.5 * sin(qsb_phase * 0.71 + 1.9)))
	fading += (dry - _mid) * (1.0 - p.qsb * (0.5 + 0.5 * sin(qsb_phase * 1.17 + 3.1)))
	var voice: float = fading
	if p.mode == "CW":
		_cw_envelope += _attack * (absf(dry) - _cw_envelope)
		var pitch: float = clampf(p.cw_pitch_hz + measurement.shift_hz, 40.0, rate * 0.45)
		_phase = fposmod(_phase + TAU * pitch / rate, TAU)
		voice = minf(_cw_envelope * 2.5, 0.7) * sin(_phase)
	elif p.mode == "USB" or p.mode == "LSB":
		voice = _frequency_shift(fading, measurement.shift_hz)
	# RF gain overload is intentional; the puzzle peaks at 4.5, not at full gain.
	var overdrive: float = 1.0 + pow(maxf(0.0, p.rf_gain - 6.0), 2.0) * 0.5
	var strength: float = db_to_linear(p.signal_db + 35.0)
	if p.mode == "FM":
		# Audio-domain narrowband FM character: carrier limiting above the noise
		# floor and 75 us de-emphasis. This does not demodulate an RF/IQ stream.
		var limited: float = tanh(voice * 2.0) * minf(1.0, strength * 8.0)
		_fm_deemphasis += _fm_alpha * (limited - _fm_deemphasis)
		voice = _fm_deemphasis
	else:
		voice = tanh(voice * strength * pow(10.0, (p.rf_gain - 4.5) / 10.0) * overdrive)
	voice *= measurement.intelligibility
	var static_level: float = p.qrn * 0.12 + (1.0 - measurement.intelligibility) * p.qrn * 0.15
	if p.mode == "FM":
		# Smooth capture knee: detuning or weak carrier lifts the hiss bed.
		var capture_strength: float = measurement.carrier * minf(1.0, strength * 8.0)
		static_level *= 0.2 + 2.8 * pow(1.0 - capture_strength, 2.0)
	var static_signal: float = noise * static_level
	# Atmospheric crashes are exponentially decaying impulses, not a recorded bed.
	if rng.randf() < p.crashes * 1.8 * dt:
		_crash = rng.randf_range(0.3, 0.8)
		crash_count += 1
	_crash *= exp(-dt / 0.11)
	static_signal += noise * _crash
	static_signal += p.hum * (0.04 * sin(TAU * 60.0 * time_s) + 0.02 * sin(TAU * 120.0 * time_s))
	# Rectifier buzz harmonics survive the speech high-pass; the fundamental does not.
	static_signal += p.hum * (0.015 * sin(TAU * 360.0 * time_s) + 0.008 * sin(TAU * 600.0 * time_s))
	static_signal += p.qrm * 0.08 * sin(TAU * (1050.0 * time_s + 18.0 * sin(time_s * 0.7)))
	# An AM carrier beating against BFO / nearby carrier produces a whistle.
	var beat: float = absf(measurement.shift_hz)
	if beat > 35.0 and beat < 3500.0:
		_beat_phase = fposmod(_beat_phase + TAU * beat * dt, TAU)
		var beat_gain := smoothstep(35.0, 80.0, beat) * (1.0 - smoothstep(3400.0, 3500.0, beat))
		static_signal += p.heterodyne * 0.1 * beat_gain * sin(_beat_phase)
	var mixed: float = voice + static_signal
	var envelope_coeff := _attack if absf(mixed) > _envelope else _release
	_envelope += envelope_coeff * (absf(mixed) - _envelope)
	if p.agc_enabled:
		agc_gain = clampf(0.12 / (_envelope + 0.008), 0.2, 8.0)
	else:
		agc_gain = 1.0
	var carrier_db: float = p.signal_db + linear_to_db(maxf(0.00001, measurement.carrier))
	if not p.squelch_enabled or carrier_db >= p.squelch_db:
		_tail = p.squelch_tail_s
	else:
		_tail = maxf(0.0, _tail - dt)
	var gate_target := 1.0 if not p.squelch_enabled or carrier_db >= p.squelch_db or _tail > 0.0 else 0.0
	gate += (_gate_open if gate_target > gate else _gate_close) * (gate_target - gate)
	return clampf(tanh(mixed * agc_gain) * gate * p.output_gain, -1.0, 1.0)

func _frequency_shift(value: float, hz: float) -> float:
	_delay[_cursor] = value
	var delayed := _delay[posmod(_cursor - HILBERT_TAPS / 2, HILBERT_TAPS)]
	var quadrature := 0.0
	if absf(hz) > 0.01 or absf(_phase) > 0.01:
		for i in range(0, HILBERT_TAPS, 2):
			quadrature += _hilbert[i] * _delay[posmod(_cursor - i, HILBERT_TAPS)]
	_cursor = (_cursor + 1) % HILBERT_TAPS
	_phase = fposmod(_phase + TAU * hz / rate, TAU)
	return delayed * cos(_phase) - quadrature * sin(_phase)

func _telephone(dry: float, noise: float, dt: float) -> float:
	var q: float = parameters.link_quality
	var impairment := 1.0 - q / 100.0
	# Below threshold: deterministic seeded 0.2–1.5 s erasures, not frame-rate RNG.
	if dropout_remaining > 0.0:
		dropout_remaining = maxf(0.0, dropout_remaining - dt)
	elif q < 40.0 and rng.randf() < ((40.0 - q) / 40.0) * 2.0 * dt:
		dropout_remaining = rng.randf_range(0.2, 1.5)
		dropout_count += 1
	if rng.randf() < impairment * 16.0 * dt:
		_crackle = rng.randf_range(-0.11, 0.11)
	_crackle *= exp(-dt / 0.004)
	var gate_target := 1.0 if q >= 15.0 and dropout_remaining <= 0.0 else 0.0
	gate += (_gate_open if gate_target > gate else _gate_close) * (gate_target - gate)
	var voice: float = tanh(dry * 2.0) * 0.5 * measurement.intelligibility * gate
	# A continuous noise curve leaves room for speech and crackle over the bed.
	var noise_gain := lerpf(0.002, 0.022, pow(impairment, 1.5))
	var line: float = voice + noise * noise_gain + _crackle * impairment
	# Silence below 15 means the whole link, including the noise bed, dies away.
	if q < 15.0:
		line *= gate
	return clampf(tanh(line) * parameters.output_gain, -1.0, 1.0)
