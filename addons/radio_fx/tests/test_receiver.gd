# SPDX-License-Identifier: MIT
extends GutTest
const Receiver = preload("../core/radio_receiver.gd")
const Intercept = preload("../core/intercept_player.gd")
const PCM = preload("../core/radio_pcm.gd")
const Harness = preload("bus_harness.tscn")

func test_independent_harness_scene_has_two_channels() -> void:
	var original := AudioServer.bus_count
	var scene := Harness.instantiate()
	add_child(scene)
	assert_eq(AudioServer.bus_count, original + 2)
	assert_eq(scene.get_node("Receiver").parameters.mode, "USB")
	assert_eq(scene.get_node("Orderwire").parameters.mode, "ORDERWIRE")
	scene.free()
	assert_eq(AudioServer.bus_count, original)

func test_owns_bus_and_removes_it_on_free() -> void:
	var original := AudioServer.bus_count
	var receiver := Receiver.new()
	add_child(receiver)
	assert_eq(AudioServer.bus_count, original + 1)
	assert_eq(AudioServer.get_bus_effect_count(AudioServer.get_bus_index(receiver.bus_name)), 11)
	receiver.free()
	assert_eq(AudioServer.bus_count, original)

func test_two_receivers_have_isolated_buses_and_parameters() -> void:
	var a := Receiver.new()
	var b := Receiver.new()
	add_child(a)
	add_child(b)
	a.set_parameters({"mode": "AM", "qrn": 1})
	assert_ne(a.bus_name, b.bus_name)
	assert_eq(b.parameters.mode, "USB")
	assert_eq(b.parameters.qrn, 0.12)
	var b_name := b.bus_name
	a.free()
	assert_gt(AudioServer.get_bus_index(b_name), 0)
	b.free()

func test_real_bus_captures_audio() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	receiver.play_synthetic()
	await wait_seconds(0.3)
	var count: int = receiver.capture.get_frames_available()
	assert_gt(count, 1000)
	var peak := 0.0
	for frame in receiver.capture.get_buffer(count):
		peak = maxf(peak, absf(frame.x))
	assert_gt(peak, 0.001)
	receiver.free()

func test_runtime_modes_set_real_filter_cutoffs() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	for pair in [["USB", 300, 2700], ["AM", 150, 5000], ["FM", 300, 3400], ["CW", 550, 850], ["ORDERWIRE", 300, 3400]]:
		receiver.set_parameters({"mode": pair[0]})
		var idx := AudioServer.get_bus_index(receiver.bus_name)
		assert_eq(AudioServer.get_bus_effect(idx, 0).cutoff_hz, float(pair[1]))
		assert_eq(AudioServer.get_bus_effect(idx, 7).cutoff_hz, float(pair[2]))
	receiver.free()

func test_narrow_bandwidth_changes_ssb_and_cw_filters() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	receiver.set_parameters({"bandwidth_hz": 100})
	var idx := AudioServer.get_bus_index(receiver.bus_name)
	assert_eq(AudioServer.get_bus_effect(idx, 7).cutoff_hz, 400.0)
	receiver.set_parameters({"mode": "CW"})
	assert_eq(AudioServer.get_bus_effect(idx, 0).cutoff_hz, 650.0)
	assert_eq(AudioServer.get_bus_effect(idx, 7).cutoff_hz, 750.0)
	receiver.free()

func test_intercept_accepts_dry_wav_and_emits_once() -> void:
	var receiver := Intercept.new()
	add_child(receiver)
	watch_signals(receiver)
	var frames := PackedVector2Array()
	frames.resize(1600)
	assert_true(receiver.play_intercept(PCM.to_wav(frames, 16000), {"offset_hz": 100}, "synthetic-group"))
	assert_signal_emitted(receiver, "intercept_started")
	assert_eq(receiver.parameters.offset_hz, 100.0)
	await wait_seconds(0.6)
	assert_signal_emit_count(receiver, "intercept_ended", 1)
	receiver.free()

func test_null_intercept_rejected() -> void:
	var receiver := Intercept.new()
	add_child(receiver)
	assert_false(receiver.play_intercept(null))
	receiver.free()

func test_pcm_stream_queue_is_bounded() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	receiver.start_pcm_stream()
	var input := PackedFloat32Array()
	input.resize(32000)
	assert_eq(receiver.push_pcm(input), 16000)
	assert_eq(receiver.dropped_pcm_frames, 16000)
	assert_eq(receiver.push_pcm(input), 0)
	assert_eq(receiver._pcm_count, 16000)
	receiver.free()

func test_stream_starvation_keeps_receiver_running() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	receiver.set_parameters({"mode": "ORDERWIRE"})
	receiver.start_pcm_stream()
	await wait_seconds(0.2)
	assert_gt(receiver.starved_pcm_frames, 0)
	assert_true(receiver.is_playing())
	receiver.stop()
	assert_false(receiver.is_playing())
	assert_eq(receiver.push_pcm(PackedFloat32Array([0.2])), 0)
	receiver.free()

func test_stop_cancels_pending_end_signal() -> void:
	var receiver := Intercept.new()
	add_child(receiver)
	watch_signals(receiver)
	var frames := PackedVector2Array([Vector2.ZERO])
	receiver.play_intercept(PCM.to_wav(frames, 16000))
	receiver.stop()
	await wait_seconds(0.3)
	assert_signal_not_emitted(receiver, "intercept_ended")
	receiver.free()

func test_live_pcm_is_processed_through_the_bus() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	receiver.set_parameters({"qrn": 0, "qrm": 0, "hum": 0, "crashes": 0, "qsb": 0, "agc_enabled": false})
	var source := PCM.synthetic(0.5)
	receiver.start_pcm_stream(source)
	await wait_seconds(0.3)
	assert_lt(receiver._pcm_count, source.size())
	var peak := 0.0
	var available: int = receiver.capture.get_frames_available()
	for frame in receiver.capture.get_buffer(available):
		peak = maxf(peak, absf(frame.x))
	assert_gt(peak, 0.01, "Dry stream reaches actual capture with all static disabled")
	receiver.free()

func test_intercept_loads_a_real_pcm_file() -> void:
	var receiver := Intercept.new()
	add_child(receiver)
	var source := PCM.synthetic(0.1)
	var frames := PackedVector2Array()
	for value in source:
		frames.append(Vector2(value, value))
	var path := "user://radio_fx_synthetic_fixture.wav"
	assert_eq(PCM.to_wav(frames, 16000).save_to_wav(path), OK)
	assert_true(receiver.play_file(path, {"mode": "AM", "signal_mode": "AM"}, "synthetic-file"))
	assert_eq(receiver.current_tag, "synthetic-file")
	assert_eq(receiver._samples.size(), 1600)
	assert_eq(DirAccess.remove_absolute(path), OK)
	receiver.free()

func test_exported_parameters_validate_before_ready_and_drive_real_bus() -> void:
	var receiver := Receiver.new()
	receiver.parameters = {"mode": "AM", "signal_mode": "AM", "rf_gain": 100, "unknown": 1}
	assert_eq(receiver.parameters.rf_gain, 10.0)
	assert_false(receiver.parameters.has("unknown"))
	add_child(receiver)
	var idx := AudioServer.get_bus_index(receiver.bus_name)
	assert_eq(AudioServer.get_bus_effect(idx, 0).cutoff_hz, 150.0)
	assert_eq(AudioServer.get_bus_effect(idx, 7).cutoff_hz, 5000.0)
	receiver.free()

func test_exported_parameters_assignment_replaces_and_patch_merges() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	receiver.parameters = {"mode": "AM", "rf_gain": 8.0}
	receiver.set_parameters({"qrn": 0.5})
	assert_eq(receiver.parameters.mode, "AM")
	assert_eq(receiver.parameters.rf_gain, 8.0)
	receiver.parameters = {"mode": "CW"}
	assert_eq(receiver.parameters.mode, "CW")
	assert_eq(receiver.parameters.rf_gain, 4.5)
	assert_eq(receiver.parameters.qrn, 0.12)
	receiver.free()

func test_parameters_and_signal_payload_are_detached_from_live_state() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	var snapshot: Dictionary = receiver.parameters
	snapshot.mode = "AM"
	assert_eq(receiver.parameters.mode, "USB")
	receiver.parameters_changed.connect(func(p, _m): p.mode = "CW")
	receiver.set_parameters({"mode": "LSB"})
	assert_eq(receiver.parameters.mode, "LSB")
	assert_eq(receiver.dsp.parameters.mode, "LSB")
	receiver.free()

func test_pcm_start_before_ready_is_safe() -> void:
	var receiver := Receiver.new()
	receiver.start_pcm_stream(PackedFloat32Array([0.5]))
	assert_false(receiver.is_playing())
	assert_eq(receiver.push_pcm(PackedFloat32Array([0.5])), 0)
	assert_false(receiver.play_samples(PackedFloat32Array([0.5])))
	receiver.free()

func test_exported_parameters_survive_packed_scene_roundtrip() -> void:
	var receiver := Receiver.new()
	receiver.name = "SyntheticReceiver"
	receiver.parameters = {"mode": "CW", "signal_mode": "CW", "cw_pitch_hz": 900.0}
	var scene := PackedScene.new()
	assert_eq(scene.pack(receiver), OK)
	receiver.free()
	var restored := scene.instantiate()
	add_child(restored)
	assert_eq(restored.parameters.mode, "CW")
	assert_eq(restored.parameters.cw_pitch_hz, 900.0)
	var idx := AudioServer.get_bus_index(restored.bus_name)
	assert_eq(AudioServer.get_bus_effect(idx, 0).cutoff_hz, 750.0)
	assert_eq(AudioServer.get_bus_effect(idx, 7).cutoff_hz, 1050.0)
	restored.free()

func test_exported_autoplay_starts_when_entering_tree() -> void:
	var receiver := Receiver.new()
	receiver.autoplay = true
	add_child(receiver)
	assert_true(receiver.is_playing())
	receiver.free()

func test_receiver_detach_and_reattach_recreates_one_bus_and_player() -> void:
	var original := AudioServer.bus_count
	var receiver := Receiver.new()
	receiver.autoplay = true
	add_child(receiver)
	remove_child(receiver)
	assert_eq(AudioServer.bus_count, original)
	assert_false(receiver.is_playing())
	receiver.parameters = {"mode": "AM", "signal_mode": "AM"}
	add_child(receiver)
	assert_eq(AudioServer.bus_count, original + 1)
	assert_eq(receiver.get_child_count(), 1)
	assert_true(receiver.is_playing())
	var idx := AudioServer.get_bus_index(receiver.bus_name)
	assert_eq(AudioServer.get_bus_effect_count(idx), 11)
	assert_eq(AudioServer.get_bus_effect(idx, 0).cutoff_hz, 150.0)
	await wait_seconds(0.2)
	var peak := 0.0
	var available: int = receiver.capture.get_frames_available()
	assert_gt(available, 1000)
	for frame in receiver.capture.get_buffer(available):
		peak = maxf(peak, absf(frame.x))
	assert_gt(peak, 0.001, "Reattached player reaches its recreated audio bus")
	receiver.free()
	assert_eq(AudioServer.bus_count, original)

func test_intercept_reattach_does_not_duplicate_end_signals() -> void:
	var receiver := Intercept.new()
	add_child(receiver)
	remove_child(receiver)
	add_child(receiver)
	watch_signals(receiver)
	assert_true(receiver.play_intercept(PCM.to_wav(PackedVector2Array([Vector2.ZERO]), 16000), {}, "synthetic-reattach"))
	await wait_seconds(0.5)
	assert_signal_emit_count(receiver, "intercept_ended", 1)
	receiver.free()
