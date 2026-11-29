# SPDX-License-Identifier: MIT
class_name RadioFXReceiver
extends Node
## Isolated runtime bus: generator → HP×4 → LP×4 → compressor → limiter → capture.
## Copy this addon anywhere under res://. No editor plugin/autoload is required.

signal parameters_changed(parameters: Dictionary, metrics: Dictionary)
signal clip_finished

const Tuning = preload("radio_tuning.gd")
const DSP = preload("radio_dsp.gd")
const PCM = preload("radio_pcm.gd")
const Profile = preload("radio_profile.gd")
@export_range(12000, 96000, 1000) var sample_rate: int = 16000
@export var random_seed: int = 1
@export var autoplay: bool = false
@export var receiver_profile: Profile
var _parameters := Tuning.sanitize({})
## Assigning replaces the complete configuration; set_parameters() merges a patch.
## Return a copy so callers cannot bypass validation by mutating a Dictionary.
@export var parameters: Dictionary = {}:
	set(value):
		_apply_parameters(value)
	get:
		return _parameters.duplicate()
var dsp: RefCounted
var capture: AudioEffectCapture
var bus_name: StringName
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _filters: Array[AudioEffectFilter] = []
var _compressor: AudioEffectCompressor
var _samples := PackedFloat32Array()
var _position := 0
var _loop := true
var _active := false
var _finished_emitted := false
var _bypass_dsp := false
var _finish_countdown := -1.0
var _streaming := false
var _pcm_ring := PackedFloat32Array()
var _pcm_read := 0
var _pcm_write := 0
var _pcm_count := 0
var dropped_pcm_frames := 0
var starved_pcm_frames := 0

func _ready() -> void:
	sample_rate = clampi(sample_rate, 12000, 96000)
	dsp = DSP.new(sample_rate, random_seed)
	_create_bus()
	if _player == null:
		_player = AudioStreamPlayer.new()
		_player.name = "RadioGenerator"
	_player.bus = bus_name
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = sample_rate
	stream.buffer_length = 0.16
	_player.stream = stream
	if _player.get_parent() == null:
		add_child(_player)
	set_parameters(parameters)
	if autoplay:
		play_synthetic()

func set_parameters(update: Dictionary) -> void:
	var merged := _parameters.duplicate()
	merged.merge(update, true)
	_apply_parameters(merged)

func _apply_parameters(settings: Dictionary) -> void:
	_parameters = Tuning.sanitize(settings)
	if dsp != null:
		dsp.configure(parameters, receiver_profile)
	if not _filters.is_empty():
		var spec: Resource = Tuning.profile(parameters.mode) if receiver_profile == null else receiver_profile
		var band: Vector2 = spec.passband(parameters.cw_pitch_hz, parameters.bandwidth_hz)
		for i in _filters.size():
			_filters[i].cutoff_hz = band.x if i < 4 else minf(band.y, sample_rate * 0.45)
		_compressor.threshold = clampf(spec.compressor_threshold_db, -60.0, 0.0)
		_compressor.ratio = clampf(spec.compressor_ratio, 1.0, 20.0)
	parameters_changed.emit(parameters.duplicate(), Tuning.metrics(parameters, receiver_profile))

func apply_preset(preset: Resource) -> void:
	## Apply a RadioFXPreset as a complete configuration and restart seeded DSP state.
	if preset == null:
		return
	random_seed = preset.seed_value
	if dsp != null:
		dsp = DSP.new(sample_rate, random_seed)
	_apply_parameters(preset.sanitized())

func play_synthetic() -> void:
	play_samples(PCM.synthetic(6.0, sample_rate), true)

func play_samples(samples: PackedFloat32Array, looping: bool = false) -> bool:
	if samples.is_empty() or not is_inside_tree() or _player == null:
		return false
	_samples = samples
	_position = 0
	_loop = looping
	_active = true
	_bypass_dsp = false
	_finished_emitted = false
	_finish_countdown = -1.0
	_streaming = false
	# Compute the first packet before starting the audio thread's consumer.
	var initial := _render_frames(mini(1024, int(sample_rate * 0.05)))
	_player.play()
	_playback = _player.get_stream_playback()
	_playback.push_buffer(initial)
	_fill()
	return true

func play_filter_probe(samples: PackedFloat32Array) -> bool:
	## Measurement utility: broadband PCM through the exact bus, bypassing RF synthesis.
	var ok := play_samples(samples, true)
	_bypass_dsp = true
	return ok

func play_wav(wav: AudioStreamWAV, looping: bool = false) -> bool:
	return play_samples(PCM.decode(wav, sample_rate), looping)

func start_pcm_stream(initial_samples: PackedFloat32Array = PackedFloat32Array()) -> void:
	## Decoded live PCM, at sample_rate. One-second bounded queue; no transport.
	if not is_inside_tree() or _player == null:
		return
	stop()
	_streaming = true
	_pcm_ring.resize(sample_rate)
	_pcm_read = 0
	_pcm_write = 0
	_pcm_count = 0
	dropped_pcm_frames = 0
	starved_pcm_frames = 0
	_active = true
	_bypass_dsp = false
	_finished_emitted = false
	push_pcm(initial_samples)
	var initial := _render_frames(mini(1024, int(sample_rate * 0.05)))
	_player.play()
	_playback = _player.get_stream_playback()
	_playback.push_buffer(initial)
	_fill()

func push_pcm(samples: PackedFloat32Array) -> int:
	## Returns accepted frames; excess input is dropped rather than growing memory.
	if not _streaming:
		return 0
	var accepted := mini(samples.size(), _pcm_ring.size() - _pcm_count)
	for i in accepted:
		_pcm_ring[_pcm_write] = samples[i]
		_pcm_write = (_pcm_write + 1) % _pcm_ring.size()
	_pcm_count += accepted
	dropped_pcm_frames += samples.size() - accepted
	return accepted

func stop() -> void:
	_finish_countdown = -1.0
	_active = false
	_streaming = false
	_pcm_count = 0
	if _player != null:
		_player.stop()
	_playback = null

func is_playing() -> bool:
	return _active

func metrics() -> Dictionary:
	return Tuning.metrics(parameters, receiver_profile)

func _process(delta: float) -> void:
	_fill()
	if _finish_countdown >= 0.0:
		_finish_countdown -= delta
		if _finish_countdown <= 0.0:
			_finish_countdown = -1.0
			if _active and _finished_emitted:
				clip_finished.emit()

func _fill() -> void:
	if not _active or _playback == null:
		return
	var count := mini(_playback.get_frames_available(), 2048)
	if count <= 0:
		return
	_playback.push_buffer(_render_frames(count))

func _render_frames(count: int) -> PackedVector2Array:
	var input := PackedFloat32Array()
	input.resize(count)
	for i in count:
		if _streaming:
			if _pcm_count > 0:
				input[i] = _pcm_ring[_pcm_read]
				_pcm_read = (_pcm_read + 1) % _pcm_ring.size()
				_pcm_count -= 1
			else:
				starved_pcm_frames += 1
		elif _position < _samples.size():
			input[i] = _samples[_position]
			_position += 1
		elif _loop:
			_position = 0
			input[i] = _samples[_position]
			_position += 1
		elif not _finished_emitted:
			_finished_emitted = true
			# Notify after queued audio and the FIR delay have drained.
			_finish_countdown = 0.20
	if _bypass_dsp:
		var frames := PackedVector2Array()
		frames.resize(count)
		for i in count:
			frames[i] = Vector2(input[i], input[i])
		return frames
	return dsp.process_buffer(input)

func _create_bus() -> void:
	bus_name = StringName("RadioFX_%s" % get_instance_id())
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, &"Master")
	for i in 8:
		var effect: AudioEffectFilter = AudioEffectHighPassFilter.new() if i < 4 else AudioEffectLowPassFilter.new()
		# Godot 4.5.1's lowest setting is one RBJ two-pole section. Explicit
		# Butterworth Qs preserve CW passband gain instead of stacking damped poles.
		effect.db = AudioEffectFilter.FILTER_6DB
		effect.resonance = 1.0 / (2.0 * cos((2.0 * (i % 4) + 1.0) * PI / 16.0))
		_filters.append(effect)
		AudioServer.add_bus_effect(idx, effect)
	_compressor = AudioEffectCompressor.new()
	_compressor.attack_us = 2000.0
	_compressor.release_ms = 250.0
	_compressor.gain = 0.0
	AudioServer.add_bus_effect(idx, _compressor)
	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -1.0
	limiter.threshold_db = -3.0
	AudioServer.add_bus_effect(idx, limiter)
	capture = AudioEffectCapture.new()
	capture.buffer_length = 20.0
	AudioServer.add_bus_effect(idx, capture)

func _exit_tree() -> void:
	stop()
	# Release the stream as well as playback before the native mixer drains.
	if _player != null: _player.stream = null
	var idx := AudioServer.get_bus_index(bus_name)
	if idx > 0:
		AudioServer.remove_bus(idx)
	_filters.clear()
	_compressor = null
	capture = null
	# Nodes can be temporarily detached/reparented. Recreate only our own bus
	# and reuse the player on the next entry, without accumulating effects.
	request_ready()
