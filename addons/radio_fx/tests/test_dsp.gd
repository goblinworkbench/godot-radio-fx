# SPDX-License-Identifier: MIT
extends GutTest
const DSP = preload("../core/radio_dsp.gd")
const PCM = preload("../core/radio_pcm.gd")
const QUIET = {"qrn": 0, "qrm": 0, "hum": 0, "crashes": 0, "heterodyne": 0, "qsb": 0, "agc_enabled": false, "output_gain": 1}

func _tone(hz: float, seconds: float = 0.5, amplitude: float = 0.2) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(16000 * seconds))
	for i in out.size():
		out[i] = amplitude * sin(TAU * hz * i / 16000)
	return out

func _power(frames: PackedVector2Array, hz: float) -> float:
	var real := 0.0
	var imaginary := 0.0
	for i in range(200, frames.size()):
		real += frames[i].x * cos(TAU * hz * i / 16000)
		imaginary += frames[i].x * sin(TAU * hz * i / 16000)
	return (real * real + imaginary * imaginary) / frames.size()

func _energy(frames: PackedVector2Array) -> float:
	var energy := 0.0
	for f in frames:
		energy += f.x * f.x
	return energy / maxf(1, frames.size())

func test_same_seed_is_sample_identical() -> void:
	var a := DSP.new()
	var b := DSP.new()
	var input := PCM.synthetic(0.1)
	assert_eq(a.process_buffer(input), b.process_buffer(input))

func test_different_seed_changes_noise() -> void:
	var a := DSP.new(16000, 1)
	var b := DSP.new(16000, 2)
	assert_ne(a.process_buffer(_tone(1000)), b.process_buffer(_tone(1000)))

func test_chunking_does_not_change_audio() -> void:
	var a := DSP.new()
	var b := DSP.new()
	var input := _tone(1000, 0.1)
	var blocks := b.process_buffer(input.slice(0, 553))
	blocks.append_array(b.process_buffer(input.slice(553)))
	assert_eq(a.process_buffer(input), blocks)

func test_usb_shifts_by_constant_hertz() -> void:
	var dsp := DSP.new()
	var p := QUIET.duplicate()
	p.offset_hz = -200
	dsp.configure(p)
	var out := dsp.process_buffer(_tone(1000))
	assert_gt(_power(out, 1200), _power(out, 800) * 30)
	assert_gt(_power(out, 1200), _power(out, 1000) * 30)

func test_two_tones_keep_their_separation() -> void:
	var dsp := DSP.new()
	var p := QUIET.duplicate()
	p.offset_hz = -200
	dsp.configure(p)
	var input := _tone(600)
	var second := _tone(1400)
	for i in input.size():
		input[i] += second[i]
	var out := dsp.process_buffer(input)
	assert_gt(_power(out, 800), _power(out, 720) * 20)
	assert_gt(_power(out, 1600), _power(out, 1680) * 20)

func test_retuning_to_zero_keeps_quadrature_energy() -> void:
	var dsp := DSP.new()
	var p := QUIET.duplicate()
	p.offset_hz = 200
	dsp.configure(p)
	dsp.process_buffer(_tone(1000, 0.123))
	dsp.configure(QUIET)
	var retuned := dsp.process_buffer(_tone(1000))
	var reference := DSP.new()
	reference.configure(QUIET)
	var clean := reference.process_buffer(_tone(1000))
	assert_between(_energy(retuned) / _energy(clean), 0.8, 1.2)

func test_lsb_shifts_down() -> void:
	var dsp := DSP.new()
	var p := QUIET.duplicate()
	p.merge({"mode": "LSB", "signal_mode": "LSB", "offset_hz": -200}, true)
	dsp.configure(p)
	var out := dsp.process_buffer(_tone(1000))
	assert_gt(_power(out, 800), _power(out, 1200) * 30)

func test_excess_rf_gain_adds_overload_harmonics() -> void:
	var clean := DSP.new()
	clean.configure(QUIET)
	var loud := DSP.new()
	var p := QUIET.duplicate()
	p.rf_gain = 9
	loud.configure(p)
	var source := _tone(500)
	var a := clean.process_buffer(source)
	var b := loud.process_buffer(source)
	assert_gt(_power(b, 1500) / _power(b, 500), _power(a, 1500) / _power(a, 500) * 20)

func test_carrier_level_changes_audio_strength() -> void:
	var a := DSP.new()
	a.configure(QUIET)
	var b := DSP.new()
	var p := QUIET.duplicate()
	p.signal_db = -65
	b.configure(p)
	var source := _tone(1000)
	assert_lt(_energy(b.process_buffer(source)), _energy(a.process_buffer(source)) * 0.01)

func test_cw_bfo_sets_tone() -> void:
	var dsp := DSP.new()
	var p := QUIET.duplicate()
	p.merge({"mode": "CW", "signal_mode": "CW", "cw_pitch_hz": 900}, true)
	dsp.configure(p)
	var out := dsp.process_buffer(_tone(1000))
	assert_gt(_power(out, 900), _power(out, 700) * 30)

func test_disconnected_antenna_removes_dry_signal() -> void:
	var dsp := DSP.new()
	var p := QUIET.duplicate()
	p.antenna_connected = false
	dsp.configure(p)
	assert_eq(_energy(dsp.process_buffer(_tone(1000))), 0.0)

func test_non_finite_input_cannot_poison_processor() -> void:
	var dsp := DSP.new()
	var out := dsp.process_buffer(PackedFloat32Array([NAN, INF, -INF, 0.1]))
	for v in out:
		assert_true(is_finite(v.x))

func test_outputs_are_bounded_in_all_modes() -> void:
	for mode in ["USB", "LSB", "AM", "FM", "CW", "ORDERWIRE"]:
		var dsp := DSP.new()
		dsp.configure({"mode": mode, "signal_mode": mode, "qrn": 1, "qrm": 1, "crashes": 1, "rf_gain": 10})
		for v in dsp.process_buffer(_tone(1000, 0.1, 1000)):
			assert_true(is_finite(v.x) and absf(v.x) <= 1.0)

func test_agc_pumps_up_after_loud_signal_disappears() -> void:
	var dsp := DSP.new()
	dsp.configure({"qrn": 0.2, "qrm": 0, "crashes": 0})
	dsp.process_buffer(_tone(1000, 0.3, 0.8))
	var loud_gain: float = dsp.agc_gain
	dsp.process_buffer(_tone(1000, 1.0, 0))
	assert_gt(dsp.agc_gain, loud_gain * 2)

func test_squelch_holds_tail_then_closes() -> void:
	var dsp := DSP.new()
	var p := QUIET.duplicate()
	p.merge({"squelch_enabled": true, "signal_db": -30, "squelch_db": -50, "squelch_tail_s": 0.2}, true)
	dsp.configure(p)
	dsp.process_buffer(_tone(1000, 0.05))
	p.signal_db = -100
	dsp.configure(p)
	dsp.process_buffer(_tone(1000, 0.1))
	assert_gt(dsp.gate, 0.99)
	dsp.process_buffer(_tone(1000, 0.5))
	assert_lt(dsp.gate, 0.001)

func test_squelch_reopens_smoothly() -> void:
	var dsp := DSP.new()
	dsp.configure({"squelch_enabled": true, "signal_db": -100})
	dsp.process_buffer(_tone(1000, 0.5))
	assert_lt(dsp.gate, 0.001)
	dsp.configure({"squelch_enabled": true, "signal_db": -30})
	dsp.process_sample(0.2)
	assert_between(dsp.gate, 0.001, 0.1)
	dsp.process_buffer(_tone(1000, 0.1))
	assert_gt(dsp.gate, 0.99)

func test_failing_orderwire_has_seeded_dropouts() -> void:
	var dsp := DSP.new(16000, 1937)
	dsp.configure({"mode": "ORDERWIRE", "link_quality": 25})
	dsp.process_buffer(_tone(1000, 10))
	assert_gt(dsp.dropout_count, 0)

func test_failing_orderwire_voice_stays_above_the_noise_bed() -> void:
	var speech := DSP.new(16000, 1937)
	var noise := DSP.new(16000, 1937)
	var settings := {"mode": "ORDERWIRE", "link_quality": 25, "output_gain": 1}
	speech.configure(settings)
	noise.configure(settings)
	var voice_power := 0.0
	var noise_power := 0.0
	var open_frames := 0
	# Identical seeds give the same noise and gate. Measure only while the
	# line carries voice; intentional erasures are covered by a separate test.
	for sample in PCM.synthetic(6):
		var mixed := speech.process_sample(sample)
		var bed := noise.process_sample(0.0)
		if speech.gate > 0.99:
			voice_power += pow(mixed - bed, 2)
			noise_power += bed * bed
			open_frames += 1
	assert_gt(open_frames, 16000)
	assert_gt(noise_power, 0.0)
	assert_gt(voice_power, noise_power, "Speech power exceeds hiss and crackle (0 dB SNR)")

func test_good_orderwire_has_no_dropouts() -> void:
	var dsp := DSP.new()
	dsp.configure({"mode": "ORDERWIRE", "link_quality": 85})
	dsp.process_buffer(_tone(1000, 2))
	assert_eq(dsp.dropout_count, 0)

func test_dead_orderwire_decays_to_silence() -> void:
	var dsp := DSP.new()
	dsp.configure({"mode": "ORDERWIRE", "link_quality": 0})
	dsp.process_buffer(_tone(1000, 1))
	assert_lt(_energy(dsp.process_buffer(_tone(1000, 0.2))), 1.0e-12)

func test_noise_and_crashes_exist_without_dry_audio() -> void:
	var dsp := DSP.new(16000, 1937)
	dsp.configure({"crashes": 1, "qrn": 1})
	assert_gt(_energy(dsp.process_buffer(_tone(1000, 3, 0))), 0.0001)
	assert_gt(dsp.crash_count, 0)

func test_selective_qsb_changes_audio() -> void:
	var a := DSP.new()
	var b := DSP.new()
	a.configure(QUIET)
	var p := QUIET.duplicate()
	p.qsb = 1
	b.configure(p)
	var input := _tone(1000)
	assert_lt(_energy(b.process_buffer(input)), _energy(a.process_buffer(input)))

func _fm(settings: Dictionary = {}) -> RefCounted:
	var dsp := DSP.new(16000, 1937)
	var p := QUIET.duplicate()
	p.merge({"mode": "FM", "signal_mode": "FM"}, true)
	p.merge(settings, true)
	dsp.configure(p)
	return dsp

func test_fm_bfo_does_not_shift_or_change_audio() -> void:
	var source := _tone(1000)
	assert_eq(_fm().process_buffer(source), _fm({"bfo_hz": 1700, "bfo_enabled": false}).process_buffer(source))

func test_fm_limits_carrier_amplitude_above_noise_floor() -> void:
	var source := _tone(1000)
	assert_eq(_fm({"signal_db": -35}).process_buffer(source), _fm({"signal_db": -15}).process_buffer(source))

func test_fm_weak_carrier_loses_voice() -> void:
	var source := _tone(1000)
	assert_lt(_energy(_fm({"signal_db": -75}).process_buffer(source)), _energy(_fm().process_buffer(source)) * 0.02)

func test_fm_deemphasis_reduces_high_tone() -> void:
	var low := _energy(_fm().process_buffer(_tone(600)))
	var high := _energy(_fm().process_buffer(_tone(3000)))
	assert_between(high / low, 0.25, 0.65)

func test_fm_weak_carrier_increases_hiss() -> void:
	var silence := _tone(1000, 0.5, 0.0)
	var clear: PackedVector2Array = _fm({"qrn": 1.0}).process_buffer(silence)
	var weak: PackedVector2Array = _fm({"qrn": 1.0, "signal_db": -90}).process_buffer(silence)
	assert_gt(_energy(weak), _energy(clear) * 30.0)

func test_fm_chunk_boundaries_preserve_deemphasis_and_rng() -> void:
	var source := _tone(1000, 0.2)
	var a := _fm({"qrn": 0.3, "qsb": 0.4})
	var b := _fm({"qrn": 0.3, "qsb": 0.4})
	var blocks: PackedVector2Array = b.process_buffer(source.slice(0, 1777))
	blocks.append_array(b.process_buffer(source.slice(1777)))
	assert_eq(a.process_buffer(source), blocks)
