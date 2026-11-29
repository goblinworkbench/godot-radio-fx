# SPDX-License-Identifier: MIT
extends Node
## Headless real-bus capture. Run demo.tscn -- --render-examples --output-dir=...

const Receiver = preload("../core/radio_receiver.gd")
const PCM = preload("../core/radio_pcm.gd")
const Tuning = preload("../core/radio_tuning.gd")
const Showcase = preload("showcase.gd")
var _output := "user://radio_fx_artifacts"
var _failed := false
var _manifest: Array = []

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="):
			_output = arg.trim_prefix("--output-dir=")
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		push_error("Cannot create output directory: " + _output)
		get_tree().quit(1)
		return
	var dry := PCM.synthetic(6.0)
	var dry_frames := PackedVector2Array()
	dry_frames.resize(dry.size())
	for i in dry.size():
		dry_frames[i] = Vector2(dry[i], dry[i])
	_failed = PCM.to_wav(dry_frames, 16000).save_to_wav(_output.path_join("dry_synthetic.wav")) != OK
	await _capture("reference_probe", {}, true, 2.0)
	for mode in ["USB", "LSB", "AM", "FM", "CW", "ORDERWIRE"]:
		await _capture(mode.to_lower() + "_probe", {"mode": mode, "signal_mode": mode}, true, 2.0)
		await _capture(mode.to_lower() + "_example", {"mode": mode, "signal_mode": mode}, false, 4.0)
	await _capture("usb_detuned", {"offset_hz": 330, "bfo_hz": 120, "heterodyne": 0.6}, false, 4.0)
	await _capture("usb_qsb_agc", {"qsb": 1.0, "qsb_rate_hz": 0.4, "qrn": 0.25, "crashes": 1.0}, false, 6.0)
	await _capture("orderwire_failing", {"mode": "ORDERWIRE", "signal_mode": "ORDERWIRE", "link_quality": 25.0}, false, 6.0)
	await _capture("orderwire_dead", {"mode": "ORDERWIRE", "link_quality": 0.0}, false, 2.0)
	await _capture("effect_reference", Showcase.CLEAN, false, 3.0, "tone")
	await _capture("effect_silence", Showcase.CLEAN, false, 3.0, "silence", true)
	for mode in ["AM", "FM"]:
		var response_settings := Showcase.CLEAN.duplicate()
		response_settings.merge({"mode": mode, "signal_mode": mode}, true)
		await _capture(mode.to_lower() + "_response", response_settings, false, 3.0, "two_tone")
	for entry in Showcase.ENTRIES:
		await _capture("effect_" + entry.id, Showcase.settings(entry), false,
			entry.get("seconds", 3.0), entry.source, entry.get("silent", false))
	var file := FileAccess.open(_output.path_join("capture_manifest.json"), FileAccess.WRITE)
	if file == null:
		_failed = true
	else:
		file.store_string(JSON.stringify({"godot": Engine.get_version_info().string,
			"mix_rate": AudioServer.get_mix_rate(), "captures": _manifest}, "\t"))
	print("RADIO_FX_RENDER_DONE captures=%s failed=%s" % [_manifest.size(), _failed])
	# Native AudioServer playback cleanup runs on the mixer thread.
	await get_tree().create_timer(0.1).timeout
	get_tree().quit.call_deferred(1 if _failed else 0)

func _capture(tag: String, settings: Dictionary, probe: bool, seconds: float,
	source: String = "synthetic", silent: bool = false) -> void:
	var receiver := Receiver.new()
	receiver.random_seed = 1937
	add_child(receiver)
	receiver.set_parameters(settings)
	var target := int(seconds * AudioServer.get_mix_rate())
	var frames := PackedVector2Array()
	frames.resize(target)
	var written := 0
	if tag == "reference_probe":
		var idx := AudioServer.get_bus_index(receiver.bus_name)
		for effect in 10:
			AudioServer.set_bus_effect_enabled(idx, effect, false)
	if probe:
		receiver.play_filter_probe(PCM.synthetic(4.0, 16000, true))
	else:
		receiver.play_samples(Showcase.samples(source, 6.0, receiver.sample_rate), true)
	# Let generator, filter, compressor and device queues settle before capture.
	await get_tree().create_timer(0.35).timeout
	receiver.capture.clear_buffer()
	var startup_skips: int = receiver._playback.get_skips()
	var deadline := Time.get_ticks_msec() + int((seconds * 3.0 + 5.0) * 1000)
	while written < target and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var available: int = receiver.capture.get_frames_available()
		if available > 0:
			var packet: PackedVector2Array = receiver.capture.get_buffer(mini(available, target - written))
			for i in packet.size():
				frames[written + i] = packet[i]
			written += packet.size()
	var total_skips: int = receiver._playback.get_skips()
	var skips := total_skips - startup_skips
	var discarded: int = receiver.capture.get_discarded_frames()
	# Stop at the measurement boundary. WAV encoding/disk I/O must not create
	# post-capture generator underruns and contaminate the streaming diagnostic.
	receiver.stop()
	var peak := 0.0
	for frame in frames:
		peak = maxf(peak, absf(frame.x))
	var result: int = PCM.to_wav(frames, int(AudioServer.get_mix_rate())).save_to_wav(_output.path_join(tag + ".wav"))
	var ok := written == target and result == OK and skips == 0 and discarded == 0
	if tag != "orderwire_dead" and not silent:
		ok = ok and peak > 0.0001
	var spec: Resource = Tuning.profile(receiver.parameters.mode)
	var band: Vector2 = spec.passband(receiver.parameters.cw_pitch_hz, receiver.parameters.bandwidth_hz)
	_manifest.append({"file": tag + ".wav", "probe": probe, "source": source,
		"seconds": seconds, "silent": silent or tag == "orderwire_dead", "frames": written, "peak": peak,
		"expected_low_hz": band.x, "expected_high_hz": band.y, "generator_skips": skips,
		"startup_generator_skips": startup_skips, "total_generator_skips": total_skips,
		"discarded_capture_frames": discarded, "dropouts": receiver.dsp.dropout_count,
		"crashes": receiver.dsp.crash_count, "ok": ok, "parameters": receiver.parameters})
	print("CAPTURE %s frames=%s peak=%.6f skips=%s startup_skips=%s discarded=%s ok=%s" % [tag, written, peak, skips, startup_skips, discarded, ok])
	_failed = _failed or not ok
	receiver.free()
	await get_tree().process_frame
