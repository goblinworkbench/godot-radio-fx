# SPDX-License-Identifier: MIT
extends GutTest
const PCM = preload("../core/radio_pcm.gd")

func test_empty_wav_is_safe() -> void:
	assert_eq(PCM.decode(AudioStreamWAV.new()).size(), 0)
	assert_eq(PCM.decode(null).size(), 0)

func test_signed_sixteen_bit_pcm_roundtrip() -> void:
	var frames := PackedVector2Array([Vector2(0.25, 0.25), Vector2(-0.5, -0.5)])
	var result := PCM.decode(PCM.to_wav(frames, 16000))
	assert_almost_eq(result[0], 0.25, 0.0001)
	assert_almost_eq(result[1], -0.5, 0.0001)

func test_signed_eight_bit_pcm() -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = 16000
	wav.data = PackedByteArray([0, 64, 192, 128])
	assert_eq(PCM.decode(wav), PackedFloat32Array([0, 0.5, -0.5, -1]))

func test_stereo_is_downmixed() -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 16000
	wav.stereo = true
	var data := PackedByteArray()
	data.resize(4)
	data.encode_s16(0, 16384)
	data.encode_s16(2, -16384)
	wav.data = data
	assert_eq(PCM.decode(wav), PackedFloat32Array([0]))

func test_resampling_has_expected_duration() -> void:
	var frames := PackedVector2Array()
	frames.resize(800)
	var result := PCM.decode(PCM.to_wav(frames, 8000), 16000)
	assert_eq(result.size(), 1600)

func test_synthetic_source_is_repeatable_and_bounded() -> void:
	var a := PCM.synthetic(0.1)
	assert_eq(a, PCM.synthetic(0.1))
	assert_eq(a.size(), 1600)
	for value in a:
		assert_true(is_finite(value) and absf(value) <= 1.0)

func test_downsampling_rejects_out_of_band_aliases() -> void:
	var low := PackedVector2Array()
	var high := PackedVector2Array()
	for i in 9600:
		var a := sin(TAU * 1000 * i / 48000.0) * 0.4
		var b := sin(TAU * 11000 * i / 48000.0) * 0.4
		low.append(Vector2(a, a))
		high.append(Vector2(b, b))
	var wanted := PCM.decode(PCM.to_wav(low, 48000), 16000)
	var unwanted := PCM.decode(PCM.to_wav(high, 48000), 16000)
	var wanted_energy := 0.0
	var alias_energy := 0.0
	for i in range(50, wanted.size() - 50):
		wanted_energy += wanted[i] * wanted[i]
		alias_energy += unwanted[i] * unwanted[i]
	assert_lt(alias_energy, wanted_energy * 0.001, "At least 30 dB alias rejection for 11 kHz → 16 kHz")

func test_resampling_preserves_dc_level() -> void:
	var frames := PackedVector2Array()
	frames.resize(480)
	frames.fill(Vector2(0.25, 0.25))
	var result := PCM.decode(PCM.to_wav(frames, 48000), 16000)
	assert_eq(result.size(), 160)
	for value in result:
		assert_almost_eq(value, 0.25, 0.0001)
