# SPDX-License-Identifier: MIT
extends SceneTree
## Sample-timed tuning and keying through the runtime DSP and receiver bus.

const Receiver = preload("../addons/radio_fx/core/radio_receiver.gd")
const PCM = preload("../addons/radio_fx/core/radio_pcm.gd")
const RATE := 16000
const SPEECH := 0.13 # Dry source RMS before the receiver.
const MASTER := 0.70 # Slightly below -3 dBFS.
const CQ := "-.-. --.-"
const CHAPTERS := [
	{"id": "dry", "seconds": 2.0, "voice": "relay"},
	{"id": "am", "seconds": 2.0, "voice": "relay", "mode": "AM", "qrn": 0.35},
	{"id": "fm", "seconds": 3.0, "voice": "fm", "mode": "FM", "qrn": 0.95},
	{"id": "usb", "seconds": 3.0, "voice": "sideband", "mode": "USB", "qrn": 0.24, "heterodyne": 0.9},
	{"id": "lsb", "seconds": 3.0, "voice": "sideband", "mode": "LSB", "qrn": 0.24, "heterodyne": 0.9},
	{"id": "qsb", "seconds": 3.0, "voice": "fading", "mode": "USB", "qrn": 0.3, "qsb": 0.98, "qsb_rate_hz": 0.8},
	{"id": "squelch", "seconds": 3.0, "voice": "copy", "reply": "reply", "mode": "FM", "qrn": 0.8,
		"squelch_enabled": true, "squelch_db": -50.0, "squelch_tail_s": 0.22},
	{"id": "cw", "seconds": 2.5, "mode": "CW", "qrn": 0.4, "cw_pitch_hz": 700.0},
	{"id": "storm", "seconds": 3.0, "voice": "storm", "seed": 1952, "mode": "AM", "qrn": 0.28, "crashes": 1.0,
		"qrm": 0.25, "hum": 0.30},
	{"id": "orderwire", "seconds": 4.0, "voice": "orderwire", "seed": 1947, "mode": "ORDERWIRE", "link_quality": 25.0},
]

func _initialize() -> void:
	_render.call_deferred()

func _render() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("Expected a directory of dry voice WAVs and an output WAV path.")
		quit(1)
		return
	var demo := PackedVector2Array()
	var mix_rate := int(AudioServer.get_mix_rate())
	for chapter in CHAPTERS:
		var speech := PackedFloat32Array()
		var reply := PackedFloat32Array()
		if chapter.has("voice"):
			speech = _voice(args[0], chapter.voice)
			if speech.is_empty():
				quit(1)
				return
		if chapter.has("reply"):
			reply = _voice(args[0], chapter.reply)
			if reply.is_empty():
				quit(1)
				return

		var receiver := Receiver.new()
		receiver.random_seed = chapter.get("seed", 1937)
		root.add_child(receiver)
		var settings := {"qrn": 0.0, "qrm": 0.0, "hum": 0.0, "crashes": 0.0, "qsb": 0.0,
			"heterodyne": 0.0, "agc_enabled": false, "output_gain": 0.85}
		settings.merge(chapter, true)
		settings.signal_mode = chapter.get("mode", "USB")
		receiver.set_parameters(settings)
		if not chapter.has("mode"):
			var bus := AudioServer.get_bus_index(receiver.bus_name)
			for effect in range(AudioServer.get_bus_effect_count(bus) - 1):
				AudioServer.set_bus_effect_enabled(bus, effect, false)

		var frames := _render_chapter(chapter, speech, reply, receiver)
		var captured := await _capture(frames, receiver, int(chapter.seconds * mix_rate))
		print("%s: %d frames, %d crashes, %d dropouts" % [
			chapter.id, captured.size(), receiver.dsp.crash_count, receiver.dsp.dropout_count])
		receiver.queue_free()
		if captured.is_empty():
			push_error("Capture failed for " + chapter.id)
			quit(1)
			return
		_master(captured, mix_rate)
		demo.append_array(captured)

	var err: int = PCM.to_wav(demo, mix_rate).save_to_wav(args[1])
	if err != OK:
		push_error("Could not write the listening demo: %s" % error_string(err))
	quit(0 if err == OK else 1)

func _voice(directory: String, name: String) -> PackedFloat32Array:
	var path := directory.path_join(name + ".wav")
	var speech := PCM.decode(AudioStreamWAV.load_from_file(path), RATE)
	var power := 0.0
	for sample in speech:
		power += sample * sample
	if power <= 0.0:
		push_error("Missing or silent dry voice: " + path)
		return PackedFloat32Array()
	var gain := SPEECH / sqrt(power / speech.size())
	for i in speech.size():
		speech[i] *= gain
	return speech

func _render_chapter(chapter: Dictionary, speech: PackedFloat32Array,
		reply: PackedFloat32Array, receiver: Receiver) -> PackedVector2Array:
	var settings := receiver.parameters
	var dynamic: bool = chapter.id in ["fm", "usb", "lsb", "squelch"]
	var key := _morse_key() if chapter.id == "cw" else PackedFloat32Array()
	var frames := PackedVector2Array()
	# Extra PCM after the edit point keeps the capture effect fed through its final block.
	frames.resize(int((chapter.seconds + 0.15) * RATE))
	for i in frames.size():
		var t := float(i) / RATE
		var dry := _at(speech, i - int(0.10 * RATE))
		if chapter.id == "fm":
			dry += _at(speech, i - int(1.82 * RATE))
		elif chapter.id == "squelch":
			dry += _at(reply, i - int(1.17 * RATE))
		elif chapter.id == "cw":
			dry = _at(key, i - int(0.10 * RATE))
		# 5 ms control steps preserve oscillator phase during tuning changes.
		if dynamic and i % 80 == 0:
			match chapter.id:
				"fm":
					settings.offset_hz = 2450.0 * (smoothstep(0.92, 1.22, t) - smoothstep(1.56, 1.82, t))
				"usb", "lsb":
					settings.offset_hz = -560.0 * (1.0 - smoothstep(0.2, 1.35, t))
				"squelch":
					settings.signal_db = -100.0 if (t >= 0.69 and t < 1.12) or t >= 2.60 else -35.0
			receiver.dsp.configure(settings, receiver.dsp.active_profile)
		var sample: float = receiver.dsp.process_sample(dry) if chapter.has("mode") else dry
		frames[i] = Vector2(sample, sample)
	return frames

func _at(samples: PackedFloat32Array, i: int) -> float:
	return samples[i] if i >= 0 and i < samples.size() else 0.0

func _morse_key() -> PackedFloat32Array:
	var key := PackedFloat32Array()
	var unit := int(0.080 * RATE)
	var letters := CQ.split(" ")
	for letter in letters:
		for symbol in letter:
			var start := key.size()
			var end := start + (3 if symbol == "-" else 1) * unit
			key.resize(end + unit)
			for i in range(start, end):
				key[i] = 0.32
		key.resize(key.size() + 2 * unit) # Total inter-letter space is three units.
	return key

func _capture(frames: PackedVector2Array, receiver: Receiver, count: int) -> PackedVector2Array:
	# Play the sample-timed DSP output through the exact filters, compressor and limiter
	# the receiver installs. A WAV source avoids generator scheduling during automation.
	var player := AudioStreamPlayer.new()
	player.bus = receiver.bus_name
	player.stream = PCM.to_wav(frames, RATE)
	receiver.add_child(player)
	var captured := PackedVector2Array()
	AudioServer.lock()
	receiver.capture.clear_buffer()
	player.play()
	AudioServer.unlock()
	var deadline := Time.get_ticks_msec() + int((frames.size() / float(RATE) + 2.0) * 1000)
	while captured.size() < count and Time.get_ticks_msec() < deadline:
		await process_frame
		var available: int = receiver.capture.get_frames_available()
		if available > 0:
			captured.append_array(receiver.capture.get_buffer(mini(available, count - captured.size())))
	player.stop()
	if captured.size() != count or receiver.capture.get_discarded_frames() != 0:
		return PackedVector2Array()
	return captured

func _master(frames: PackedVector2Array, mix_rate: int) -> void:
	var power := 0.0
	for frame in frames:
		power += frame.x * frame.x
	var gain := 0.135 / maxf(0.001, sqrt(power / frames.size()))
	var fade := 0.016 * mix_rate
	for i in frames.size():
		var edge := minf(1.0, minf(i, frames.size() - 1 - i) / fade)
		frames[i] = Vector2.ONE * (MASTER * tanh(frames[i].x * gain / MASTER) * edge)
