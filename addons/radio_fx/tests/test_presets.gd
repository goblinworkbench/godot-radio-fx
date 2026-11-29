# SPDX-License-Identifier: MIT
extends GutTest
const Receiver = preload("../core/radio_receiver.gd")
const PRESETS = [preload("../data/clear_voice.tres"), preload("../data/distant_voice.tres"), preload("../data/storm.tres"), preload("../data/failing_line.tres")]

func test_all_presets_are_valid_data() -> void:
	for preset in PRESETS:
		assert_ne(preset.title, "")
		var settings: Dictionary = preset.sanitized()
		for key in preset.settings:
			assert_eq(settings[key], preset.settings[key], preset.title + ": " + key)

func test_preset_application_resets_unspecified_controls() -> void:
	var receiver := Receiver.new()
	add_child(receiver)
	receiver.set_parameters({"offset_hz": 12000, "bfo_enabled": false})
	receiver.apply_preset(PRESETS[0])
	assert_eq(receiver.parameters.offset_hz, 0.0)
	assert_true(receiver.parameters.bfo_enabled)
	assert_eq(receiver.random_seed, PRESETS[0].seed_value)
	receiver.free()

func test_failing_line_selects_orderwire() -> void:
	assert_eq(PRESETS[3].sanitized().mode, "ORDERWIRE")
	assert_eq(PRESETS[3].sanitized().link_quality, 25.0)
