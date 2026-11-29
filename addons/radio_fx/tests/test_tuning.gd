# SPDX-License-Identifier: MIT
extends GutTest
const T = preload("../core/radio_tuning.gd")
const Profile = preload("../core/radio_profile.gd")

func test_every_profile_has_live_script_properties() -> void:
	for mode in T.PROFILES:
		var spec: Resource = T.profile(mode)
		assert_true(spec is Profile, mode)
		assert_eq(spec.mode, mode)
		assert_gt(spec.tuning_width_hz, 0.0)

func test_perfect_usb_is_one() -> void:
	assert_eq(T.metrics({}).intelligibility, 1.0)

func test_perfect_lsb_is_one() -> void:
	assert_eq(T.metrics({"mode": "LSB", "signal_mode": "LSB"}).intelligibility, 1.0)

func test_grounded_antenna_is_zero() -> void:
	assert_eq(T.metrics({"antenna_connected": false}).intelligibility, 0.0)

func test_bfo_off_blocks_ssb() -> void:
	assert_eq(T.metrics({"bfo_enabled": false}).intelligibility, 0.0)

func test_am_does_not_need_bfo() -> void:
	assert_eq(T.metrics({"mode": "AM", "signal_mode": "AM", "bfo_enabled": false}).intelligibility, 1.0)

func test_cw_needs_bfo() -> void:
	assert_eq(T.metrics({"mode": "CW", "signal_mode": "CW", "bfo_enabled": false}).intelligibility, 0.0)

func test_wrong_mode_is_unintelligible() -> void:
	for mode in ["LSB", "AM", "CW"]:
		assert_eq(T.metrics({"mode": mode}).intelligibility, 0.0, mode)

func test_half_tuning_width_halves_intelligibility() -> void:
	assert_almost_eq(T.metrics({"offset_hz": 750}).intelligibility, 0.5, 0.00001)

func test_tuning_is_symmetric() -> void:
	assert_eq(T.metrics({"offset_hz": -300}).intelligibility, T.metrics({"offset_hz": 300}).intelligibility)

func test_tuning_boundary_and_beyond_are_zero() -> void:
	for hz in [-12000, -1500, 1500, 12000]:
		assert_eq(T.metrics({"offset_hz": hz}).intelligibility, 0.0)

func test_bfo_half_width_halves_intelligibility() -> void:
	assert_almost_eq(T.metrics({"bfo_hz": 400}).intelligibility, 0.5, 0.00001)

func test_factors_multiply() -> void:
	assert_almost_eq(T.metrics({"offset_hz": 750, "bfo_hz": 400}).intelligibility, 0.25, 0.00001)

func test_equal_opposite_offsets_do_not_cheat_carrier_tuning() -> void:
	var m := T.metrics({"offset_hz": 400, "bfo_hz": -400})
	assert_eq(m.shift_hz, 0.0)
	assert_lt(m.intelligibility, 0.5)

func test_sidebands_shift_opposite_directions() -> void:
	assert_eq(T.metrics({"offset_hz": 200, "bfo_hz": 50}).shift_hz, -250.0)
	assert_eq(T.metrics({"mode": "LSB", "offset_hz": 200, "bfo_hz": 50}).shift_hz, 250.0)

func test_meter_ignores_bfo_and_demodulation_mode() -> void:
	assert_eq(T.metrics({"bfo_enabled": false, "bfo_hz": 800, "mode": "LSB"}).carrier, 1.0)

func test_meter_tracks_antenna_and_offset() -> void:
	assert_eq(T.metrics({"antenna_connected": false}).carrier, 0.0)
	assert_almost_eq(T.metrics({"offset_hz": 750}).carrier, 0.5, 0.00001)

func test_puzzle_win_threshold() -> void:
	assert_gte(T.metrics({"offset_hz": 150, "bfo_hz": 50}).intelligibility, 0.8)
	assert_lt(T.metrics({"offset_hz": 450, "bfo_hz": 150}).intelligibility, 0.8)

func test_rf_gain_peaks_at_four_point_five() -> void:
	for gain in [0, 2, 7, 10]:
		assert_lt(T.metrics({"rf_gain": gain}).intelligibility, 1.0)

func test_bandwidth_extremes_match_design() -> void:
	assert_almost_eq(T.metrics({"bandwidth_hz": 100}).intelligibility, 0.2, 0.00001)
	assert_almost_eq(T.metrics({"bandwidth_hz": 16000}).intelligibility, 0.6, 0.00001)

func test_two_and_four_kilohertz_are_usable() -> void:
	assert_eq(T.metrics({"bandwidth_hz": 2000}).intelligibility, 1.0)
	assert_eq(T.metrics({"bandwidth_hz": 4000}).intelligibility, 1.0)

func test_custom_profile_changes_tuning_tolerance() -> void:
	var spec := Profile.new()
	spec.tuning_width_hz = 2000
	assert_almost_eq(T.metrics({"offset_hz": 1000}, spec).intelligibility, 0.5, 0.00001)

func test_all_parameter_bounds() -> void:
	for key in T.LIMITS:
		assert_eq(T.sanitize({key: -1.0e20})[key], T.LIMITS[key].x, key + " lower")
		assert_eq(T.sanitize({key: 1.0e20})[key], T.LIMITS[key].y, key + " upper")

func test_nan_inf_and_wrong_types_fall_back() -> void:
	for key in T.LIMITS:
		for bad in [NAN, INF, -INF, "oops", null, [], {}]:
			assert_eq(T.sanitize({key: bad})[key], T.DEFAULTS[key], key)

func test_boolean_values_require_booleans() -> void:
	assert_true(T.sanitize({"bfo_enabled": "false"}).bfo_enabled)
	assert_false(T.sanitize({"bfo_enabled": false}).bfo_enabled)

func test_unknown_modes_and_fields_are_rejected() -> void:
	var result := T.sanitize({"mode": "FUTURE", "secret": "synthetic"})
	assert_eq(result.mode, "USB")
	assert_false(result.has("secret"))

func test_sanitize_does_not_mutate_input_or_defaults() -> void:
	var raw := {"rf_gain": 100}
	var result := T.sanitize(raw)
	result.qrn = 1
	assert_eq(raw.rf_gain, 100)
	assert_eq(T.DEFAULTS.qrn, 0.12)

func test_orderwire_thresholds() -> void:
	assert_eq(T.metrics({"mode": "ORDERWIRE", "link_quality": 15}).intelligibility, 0.0)
	assert_eq(T.metrics({"mode": "ORDERWIRE", "link_quality": 0}).intelligibility, 0.0)
	assert_eq(T.metrics({"mode": "ORDERWIRE", "link_quality": 100}).intelligibility, 1.0)

func test_cw_passband_follows_pitch() -> void:
	assert_eq(T.profile("CW").passband(1000), Vector2(850, 1150))

func test_invalid_profile_band_is_clamped() -> void:
	var spec := Profile.new()
	spec.low_hz = -100
	spec.high_hz = -50
	assert_eq(spec.passband(), Vector2(40, 90))

func test_empty_bandwidth_table_is_safe() -> void:
	var spec := Profile.new()
	spec.bandwidths_hz = []
	assert_eq(spec.bandwidth_weight(500), 1.0)

func test_tuning_sweep_is_bounded() -> void:
	for mode in T.PROFILES:
		for offset in range(-12000, 12001, 200):
			var value: float = T.metrics({"mode": mode, "signal_mode": mode, "offset_hz": offset}).intelligibility
			assert_true(is_finite(value) and value >= 0 and value <= 1)

func test_fm_is_a_valid_mode_and_has_no_bfo_requirement() -> void:
	var p := T.sanitize({"mode": "FM", "signal_mode": "FM", "bfo_enabled": false, "bfo_hz": 3000})
	assert_eq(p.mode, "FM")
	assert_eq(p.signal_mode, "FM")
	assert_eq(T.metrics(p).intelligibility, 1.0)
	assert_eq(T.metrics(p).shift_hz, 0.0)
	assert_eq(T.profile("FM").passband(), Vector2(300, 3400))

func test_fm_rejects_wrong_source_mode_and_disconnected_antenna() -> void:
	assert_eq(T.metrics({"mode": "FM", "signal_mode": "AM"}).intelligibility, 0.0)
	assert_eq(T.metrics({"mode": "FM", "signal_mode": "FM", "antenna_connected": false}).intelligibility, 0.0)
	assert_eq(T.metrics({"mode": "FM", "signal_mode": "FM", "offset_hz": 2500}).carrier, 0.0)
