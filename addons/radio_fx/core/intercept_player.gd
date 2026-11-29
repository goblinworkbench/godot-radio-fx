# SPDX-License-Identifier: MIT
class_name RadioFXInterceptPlayer
extends "radio_receiver.gd"
## Number-station/intercept helper. Feed a dry WAV plus a parameter dictionary.
## Supply your own licensed voice; the demo uses an original synthetic source.

signal intercept_started(tag: String)
signal intercept_ended(tag: String)
var current_tag := ""

func _ready() -> void:
	super._ready()
	if not clip_finished.is_connected(_on_clip_finished):
		clip_finished.connect(_on_clip_finished)

func _on_clip_finished() -> void:
	intercept_ended.emit(current_tag)

func play_intercept(wav: AudioStreamWAV, settings: Dictionary = {}, tag: String = "intercept", looping: bool = false) -> bool:
	if wav == null:
		return false
	set_parameters(settings)
	if not play_wav(wav, looping):
		return false
	current_tag = tag
	intercept_started.emit(tag)
	return true

func play_file(path: String, settings: Dictionary = {}, tag: String = "intercept", looping: bool = false) -> bool:
	var wav := AudioStreamWAV.load_from_file(path)
	return play_intercept(wav, settings, tag, looping) if wav != null else false
