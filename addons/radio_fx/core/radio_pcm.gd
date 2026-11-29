# SPDX-License-Identifier: MIT
class_name RadioFXPCM
extends RefCounted
## Dry WAV decoder and owned procedural test signals (no third-party audio).

static func decode(wav: AudioStreamWAV, target_rate: int = 16000) -> PackedFloat32Array:
	target_rate = clampi(target_rate, 8000, 96000)
	var out := PackedFloat32Array()
	if wav == null or wav.mix_rate <= 0 or wav.data.is_empty():
		return out
	if wav.format != AudioStreamWAV.FORMAT_8_BITS and wav.format != AudioStreamWAV.FORMAT_16_BITS:
		push_error("RadioFX: supply uncompressed 8/16-bit PCM WAV; ADPCM/QOA are not supported.")
		return out
	var bytes := 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
	var channels := 2 if wav.stereo else 1
	var data := wav.data
	var frames := data.size() / (bytes * channels)
	if frames < 1:
		return out
	var mono := PackedFloat32Array()
	mono.resize(frames)
	for i in frames:
		var sample := 0.0
		for c in channels:
			var pos := (i * channels + c) * bytes
			# Godot stores imported 8-bit PCM signed, unlike a RIFF file's unsigned data.
			if bytes == 2:
				sample += data.decode_s16(pos) / 32768.0
			else:
				var v := int(data[pos])
				sample += (v if v < 128 else v - 256) / 128.0
		mono[i] = sample / channels
	if target_rate == wav.mix_rate:
		return mono
	var count := maxi(1, int(frames * float(target_rate) / wav.mix_rate))
	out.resize(count)
	var kernels: Array[PackedFloat32Array] = []
	if wav.mix_rate > target_rate:
		# Polyphase windowed-sinc low-pass before decimation. The native bus
		# filters cannot remove aliases once they have folded into voice frequencies.
		var cutoff := 0.45 * target_rate / wav.mix_rate
		for phase in 128:
			var kernel := PackedFloat32Array()
			var total := 0.0
			for tap in range(-15, 17):
				var x := tap - phase / 128.0
				var sinc := 2.0 * cutoff if absf(x) < 0.00001 else sin(TAU * cutoff * x) / (PI * x)
				var weight := sinc * (0.5 + 0.5 * cos(PI * x / 17.0))
				kernel.append(weight)
				total += weight
			for tap in kernel.size():
				kernel[tap] /= total
			kernels.append(kernel)
	for i in count:
		var source := i * float(wav.mix_rate) / target_rate
		var left := mini(int(source), frames - 1)
		if kernels.is_empty():
			out[i] = lerpf(mono[left], mono[mini(left + 1, frames - 1)], source - left)
		else:
			var kernel := kernels[mini(127, int((source - left) * 128))]
			var value := 0.0
			for tap in kernel.size():
				value += mono[clampi(left + tap - 15, 0, frames - 1)] * kernel[tap]
			out[i] = value
	return out

static func synthetic(seconds: float = 6.0, rate: int = 16000, probe: bool = false) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(seconds * rate))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in out.size():
		var t := float(i) / rate
		if probe:
			out[i] = rng.randf_range(-0.3, 0.3)
		else:
			# A clearly synthetic, syllabic harmonic source; deliberately no speech/names.
			var envelope := pow(maxf(0.0, sin(TAU * 2.3 * t)), 0.65) * (0.6 + 0.4 * sin(TAU * 0.41 * t))
			var voice := 0.0
			for h in range(1, 18):
				voice += sin(TAU * (120.0 * h * t + 0.2 * sin(t * 3.0))) / (h * 7.0)
			out[i] = voice * envelope
	return out

static func to_wav(frames: PackedVector2Array, rate: int) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	var data := PackedByteArray()
	data.resize(frames.size() * 2)
	for i in frames.size():
		var v := clampf((frames[i].x + frames[i].y) * 0.5, -1, 1)
		data.encode_s16(i * 2, int(v * 32767.0))
	wav.data = data
	return wav
