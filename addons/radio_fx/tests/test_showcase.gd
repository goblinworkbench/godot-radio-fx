# SPDX-License-Identifier: MIT
extends GutTest

const Showcase = preload("../demo/showcase.gd")
const Receiver = preload("../core/radio_receiver.gd")

func test_every_audition_can_replace_a_dirty_receiver_configuration() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	for entry in Showcase.ENTRIES:
		receiver.parameters = {"mode": "ORDERWIRE", "signal_mode": "AM", "offset_hz": 12000,
			"bfo_enabled": false, "squelch_enabled": true, "output_gain": 0.0}
		receiver.apply_preset(Showcase.preset(entry))
		assert_true(receiver.play_samples(Showcase.samples(entry.source, 0.1), true), entry.id)
		assert_eq(receiver.parameters, Showcase.preset(entry).sanitized(), entry.id)
		assert_gt(receiver.parameters.output_gain, 0.0, entry.id)
		assert_eq(receiver.random_seed, 1937, entry.id)
	receiver.free()

func test_replaying_audition_resets_its_seed_and_processor_history() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	var recipe: Dictionary = Showcase.ENTRIES[4]
	var input := Showcase.samples("tone", 0.2)
	receiver.apply_preset(Showcase.preset(recipe))
	var first: PackedVector2Array = receiver.dsp.process_buffer(input)
	receiver.dsp.process_buffer(input)
	receiver.apply_preset(Showcase.preset(recipe))
	assert_eq(receiver.dsp.process_buffer(input), first)
	receiver.free()

func test_fixture_sources_are_repeatable_finite_and_bounded() -> void:
	for source in ["synthetic", "tone", "silence", "two_tone"]:
		var frames: PackedFloat32Array = Showcase.samples(source, 0.1)
		assert_eq(frames.size(), 1600, source)
		assert_eq(frames, Showcase.samples(source, 0.1), source)
		var peak := 0.0
		for sample in frames:
			peak = maxf(peak, absf(sample))
		assert_between(peak, 0.0, 1.0, source)
