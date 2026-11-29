# SPDX-License-Identifier: MIT
@tool
class_name RadioFXPreset
extends Resource
## Audition and scripted cue data. Seed is separate from bounded control settings.
const Tuning = preload("radio_tuning.gd")
@export var title: String = "Custom receiver"
@export var seed_value: int = 1937
@export var settings: Dictionary = {}

func sanitized() -> Dictionary:
	return Tuning.sanitize(settings)
