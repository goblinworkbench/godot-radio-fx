# SPDX-License-Identifier: MIT
extends SceneTree
## Export the original vector icon through Godot's own SVG loader.

func _initialize() -> void:
	var output := "/output/radio_fx_icon.png"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
	var image := Image.new()
	var result := image.load_svg_from_string(FileAccess.get_file_as_string("res://addons/radio_fx/icon.svg"))
	if result == OK and image.get_size() == Vector2i(256, 256):
		result = image.save_png(output)
	else:
		result = ERR_INVALID_DATA
	print("RADIO_FX_ICON_%s size=256x256" % ["PASS" if result == OK else "FAIL"])
	quit(0 if result == OK else 1)
