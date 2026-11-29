# SPDX-License-Identifier: MIT
extends SceneTree
const DSP = preload("../addons/radio_fx/core/radio_dsp.gd")
const PCM = preload("../addons/radio_fx/core/radio_pcm.gd")

func _initialize() -> void:
	var results: Array = []
	var failed := false
	var dry := PCM.synthetic(2.0)
	for mode in ["USB", "LSB", "AM", "FM", "CW", "ORDERWIRE"]:
		var dsp := DSP.new(16000, 1937)
		dsp.configure({"mode": mode, "signal_mode": mode, "offset_hz": 200, "link_quality": 25, "crashes": 1, "qsb": 1})
		var start := Time.get_ticks_usec()
		var frames: PackedVector2Array = dsp.process_buffer(dry)
		var elapsed := (Time.get_ticks_usec() - start) / 1000000.0
		var ratio := elapsed / 2.0
		results.append({"mode": mode, "audio_seconds": 2, "elapsed_seconds": elapsed, "cpu_fraction": ratio, "frames": frames.size()})
		print("BENCHMARK %s audio=2.0s cpu=%.4fs fraction=%.3f" % [mode, elapsed, ratio])
		failed = failed or ratio >= 0.75
	var output := "/output/benchmark.json"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"sample_rate": 16000, "godot": Engine.get_version_info().string, "results": results, "pass": not failed}, "\t"))
	else:
		failed = true
	print("RADIO_FX_BENCHMARK_%s modes=%s" % ["FAIL" if failed else "PASS", results.size()])
	quit(1 if failed else 0)
