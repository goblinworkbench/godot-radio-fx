# SPDX-License-Identifier: MIT
@tool
class_name RadioFXProfile
extends Resource
## Editable receiver passband and puzzle tolerances. Frequencies are Hz.

@export var mode: String = "USB"
@export var low_hz: float = 300.0
@export var high_hz: float = 2700.0
@export var tuning_width_hz: float = 1500.0
@export var bfo_width_hz: float = 800.0
@export var needs_bfo: bool = true
@export var restrict_bandwidth: bool = true
@export var compressor_threshold_db: float = -18.0
@export var compressor_ratio: float = 3.0
@export var bandwidths_hz: PackedFloat32Array = [100, 1000, 2000, 2400, 4000, 8000, 16000]
@export var bandwidth_weights: PackedFloat32Array = [0.2, 0.65, 1, 1, 1, 0.8, 0.6]

func passband(cw_pitch_hz: float = 700.0, bandwidth_hz: float = INF) -> Vector2:
	if mode == "CW":
		var half_width := minf(150.0, maxf(50.0, bandwidth_hz * 0.5)) if restrict_bandwidth else 150.0
		return Vector2(clampf(cw_pitch_hz - half_width, 100.0, 2850.0), clampf(cw_pitch_hz + half_width, 300.0, 3150.0))
	var lo := clampf(low_hz, 40.0, 5000.0)
	var hi := clampf(high_hz, lo + 50.0, 6000.0)
	if restrict_bandwidth:
		hi = minf(hi, lo + maxf(100.0, bandwidth_hz))
	return Vector2(lo, hi)

func bandwidth_weight(hz: float) -> float:
	if bandwidths_hz.size() != bandwidth_weights.size() or bandwidths_hz.is_empty():
		return 1.0
	if hz <= bandwidths_hz[0]:
		return clampf(bandwidth_weights[0], 0.0, 1.0)
	for i in range(1, bandwidths_hz.size()):
		if hz <= bandwidths_hz[i]:
			var width := maxf(1.0, bandwidths_hz[i] - bandwidths_hz[i - 1])
			return clampf(lerpf(bandwidth_weights[i - 1], bandwidth_weights[i], (hz - bandwidths_hz[i - 1]) / width), 0.0, 1.0)
	return clampf(bandwidth_weights[-1], 0.0, 1.0)
