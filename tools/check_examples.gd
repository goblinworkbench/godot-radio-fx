# SPDX-License-Identifier: MIT
extends SceneTree
## Compile and execute the README snippets against the actual runtime addon.

var _failed := false

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error("Documentation example: " + message)

func _run() -> void:
	var pattern := RegEx.new()
	pattern.compile("```gdscript\\n([\\s\\S]*?)\\n```")
	var snippets := 0
	var initial_buses := AudioServer.bus_count
	for document in ["res://README.md", "res://addons/radio_fx/README.md"]:
		var matches := pattern.search_all(FileAccess.get_file_as_string(document))
		_expect(not matches.is_empty(), "no GDScript in " + document)
		for matched in matches:
			var script := GDScript.new()
			script.source_code = matched.get_string(1)
			if script.reload() != OK:
				_expect(false, "compile failed in " + document)
				continue
			var example: Node = script.new()
			root.add_child(example)
			await create_timer(0.15).timeout
			var receiver: Node = example.get("radio")
			_expect(receiver != null and receiver.is_playing(), "playback failed in " + document)
			_expect(AudioServer.bus_count == initial_buses + 1, "bus missing in " + document)
			if example.has_method("tune"):
				example.call("tune", 120.0)
			else:
				example.call("update_tuning", 120.0)
			_expect(receiver.parameters.offset_hz == 120.0, "tuning failed in " + document)
			example.free()
			await process_frame
			_expect(AudioServer.bus_count == initial_buses, "bus leaked from " + document)
			snippets += 1
	_expect(snippets == 2, "expected two executable examples")
	print("RADIO_FX_DOC_EXAMPLES_%s snippets=%s" % ["FAIL" if _failed else "PASS", snippets])
	await create_timer(0.1).timeout
	quit.call_deferred(1 if _failed else 0)
