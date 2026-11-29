# SPDX-License-Identifier: MIT
extends Control
## Standalone audition scene. Also provides the headless offline rendering entrypoint.

const Receiver = preload("../core/intercept_player.gd")
const Renderer = preload("render_examples.gd")
const Showcase = preload("showcase.gd")
const MODES = ["USB", "LSB", "AM", "CW", "ORDERWIRE", "FM"]
const PRESETS = [preload("../data/clear_voice.tres"), preload("../data/distant_voice.tres"), preload("../data/storm.tres"), preload("../data/failing_line.tres")]
var receiver: Node
var _status: Label
var _meter: ProgressBar
var _mode: OptionButton
var _signal_mode: OptionButton
var _sliders: Dictionary = {}
var _labels: Dictionary = {}
var _checkboxes: Dictionary = {}
var _dialog: FileDialog
var _source: Label
var _showcase: OptionButton
var _hint: Label
var _demo_sources: Dictionary = {}
var _quit_after := -1.0
var _quit_code := 0

func _ready() -> void:
	if "--render-examples" in OS.get_cmdline_user_args():
		var renderer := Renderer.new()
		add_child(renderer)
		return
	receiver = Receiver.new()
	add_child(receiver)
	_build_ui()
	# Synthesize once before playback; switching auditions must not block the
	# generator while recomputing six seconds of the same fixture.
	for source in ["synthetic", "tone", "silence"]:
		_demo_sources[source] = Showcase.samples(source)
	receiver.parameters_changed.connect(_update_status)
	_play_synthetic()
	_update_status(receiver.parameters, receiver.metrics())
	if "--smoke-ui" in OS.get_cmdline_user_args():
		await get_tree().create_timer(0.4).timeout
		_mode.select(4)
		_change_mode(4)
		_sliders["link_quality"].value = 25
		_smoke_expect(receiver.parameters.mode == "ORDERWIRE" and receiver.parameters.link_quality == 25.0, "orderwire controls")
		await get_tree().create_timer(0.4).timeout
		_mode.select(0)
		_change_mode(0)
		_sliders["offset_hz"].value = 150
		_smoke_expect(receiver.parameters.offset_hz == 150.0, "offset control")
		_signal_mode.select(1)
		_signal_mode.item_selected.emit(1)
		_smoke_expect(receiver.parameters.signal_mode == "LSB", "source mode control")
		await get_tree().create_timer(0.5).timeout
		for index in MODES.size():
			_mode.select(index)
			_mode.item_selected.emit(index)
		for index in Showcase.ENTRIES.size():
			_showcase.select(index)
			_showcase.item_selected.emit(index)
			var entry: Dictionary = Showcase.ENTRIES[index]
			for key in entry.settings:
				_smoke_expect(receiver.parameters[key] == entry.settings[key], "showcase " + entry.id + ": " + key)
			_smoke_expect(receiver.is_playing(), "showcase playback " + entry.id)
		for key in _sliders:
			var slider: HSlider = _sliders[key]
			var original := slider.value
			slider.value = slider.min_value + (slider.max_value - slider.min_value) * 0.6
			slider.value = original
		for key in _checkboxes:
			var check: CheckBox = _checkboxes[key]
			check.button_pressed = not check.button_pressed
			check.button_pressed = not check.button_pressed
		receiver.apply_preset(PRESETS[3])
		_sync_controls()
		_smoke_expect(_signal_mode.get_item_text(_signal_mode.selected) == "Source: ORDERWIRE", "preset source mode")
		_reset()
		_smoke_expect(receiver.metrics().intelligibility > 0.99 and receiver.random_seed == 1, "reset tuning and seed")
		print("RADIO_FX_UI_SMOKE_%s controls=%s showcases=%s modes=%s buses=%s" % ["OK" if _quit_code == 0 else "FAIL", _sliders.size() + _checkboxes.size(), Showcase.ENTRIES.size(), MODES.size(), AudioServer.bus_count])
		receiver.stop()
		receiver.free()
		receiver = null
		_quit_after = 0.25
		return
	if "--screenshot" in OS.get_cmdline_user_args():
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--screenshot-audition="):
				var audition_id := arg.trim_prefix("--screenshot-audition=")
				for index in Showcase.ENTRIES.size():
					if Showcase.ENTRIES[index].id == audition_id:
						_audition(index)
						break
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var path := "user://radio_fx_demo.png"
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--screenshot-path="):
				path = arg.trim_prefix("--screenshot-path=")
		var result := image.save_png(path)
		print("RADIO_FX_SCREENSHOT %s result=%s" % [path, result])
		receiver.stop()
		receiver.free()
		receiver = null
		image = null
		_quit_code = result
		_quit_after = 0.25

func _smoke_expect(condition: bool, description: String) -> void:
	if not condition:
		push_error("Radio FX demo smoke failed: " + description)
		_quit_code = 1

func _process(delta: float) -> void:
	# Let screenshot locals/coroutine state and native playback releases finish
	# before shutdown, rather than quitting from a timer's resume stack.
	if _quit_after < 0.0: return
	_quit_after -= delta
	if _quit_after <= 0.0:
		_quit_after = -1.0
		get_tree().quit.call_deferred(_quit_code)

func _build_ui() -> void:
	var theme := Theme.new()
	theme.default_font_size = 16
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("101c22")
	panel.content_margin_left = 24
	panel.content_margin_right = 24
	panel.content_margin_top = 14
	panel.content_margin_bottom = 14
	theme.set_stylebox("panel", "PanelContainer", panel)
	self.theme = theme
	var background := ColorRect.new()
	background.color = Color("080f13")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	scroll.add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)
	var top := HBoxContainer.new()
	root.add_child(top)
	var title := Label.new()
	title.text = "RADIO / FX     ·     GOBLIN WORKBENCH"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("e8c783"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_mode = OptionButton.new()
	for item in MODES:
		_mode.add_item(item)
	_mode.item_selected.connect(_change_mode)
	top.add_child(_mode)
	_signal_mode = OptionButton.new()
	for mode in MODES:
		_signal_mode.add_item("Source: " + mode)
	_signal_mode.item_selected.connect(func(index): receiver.set_parameters({"signal_mode": MODES[index]}))
	top.add_child(_signal_mode)
	var help := Label.new()
	help.text = "Match receiver mode to source, bring the carrier in, then zero the BFO. All demo sounds are procedural."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(help)
	var audition_row := HBoxContainer.new()
	audition_row.add_theme_constant_override("separation", 12)
	root.add_child(audition_row)
	var audition_label := Label.new()
	audition_label.text = "QUICK AUDITION"
	audition_label.add_theme_color_override("font_color", Color("e8c783"))
	audition_row.add_child(audition_label)
	_showcase = OptionButton.new()
	_showcase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for entry in Showcase.ENTRIES:
		_showcase.add_item(entry.title)
	_showcase.selected = -1
	_showcase.text = "Choose an effect…"
	_showcase.item_selected.connect(_audition)
	audition_row.add_child(_showcase)
	_hint = Label.new()
	_hint.text = "Choose an effect to hear a controlled example, then explore the controls below."
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_color_override("font_color", Color("a7b5bb"))
	root.add_child(_hint)
	var meter_panel := PanelContainer.new()
	root.add_child(meter_panel)
	var meter_box := VBoxContainer.new()
	meter_panel.add_child(meter_box)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 19)
	_status.add_theme_color_override("font_color", Color("8bd6bc"))
	meter_box.add_child(_status)
	_meter = ProgressBar.new()
	_meter.max_value = 1
	_meter.show_percentage = false
	_meter.custom_minimum_size.y = 14
	meter_box.add_child(_meter)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 18)
	root.add_child(columns)
	var tuning := _section(columns, "01   TUNING & DETECTION")
	_slider(tuning, "offset_hz", "Frequency offset · Hz", -3000, 3000, 10)
	_slider(tuning, "bfo_hz", "BFO error · Hz", -3000, 3000, 5)
	_slider(tuning, "bandwidth_hz", "Bandwidth · Hz", 100, 16000, 100)
	_slider(tuning, "rf_gain", "RF gain", 0, 10, 0.1)
	_slider(tuning, "cw_pitch_hz", "CW oscillator · Hz", 250, 2500, 10)
	_slider(tuning, "signal_db", "Carrier level · dB", -100, 0, 1)
	_slider(tuning, "squelch_db", "Squelch threshold · dB", -100, 0, 1)
	_slider(tuning, "squelch_tail_s", "Squelch tail · seconds", 0, 2, 0.01)
	_check(tuning, "bfo_enabled", "BFO on")
	_check(tuning, "antenna_connected", "Antenna connected")
	_check(tuning, "agc_enabled", "Automatic gain control")
	_check(tuning, "squelch_enabled", "Squelch on")
	var atmosphere := _section(columns, "02   PROPAGATION & LINE")
	_slider(atmosphere, "qrn", "QRN · atmospheric hiss", 0, 1, 0.01)
	_slider(atmosphere, "crashes", "Atmospheric crashes", 0, 1, 0.01)
	_slider(atmosphere, "qrm", "QRM · interfering carrier", 0, 1, 0.01)
	_slider(atmosphere, "hum", "Mains hum & rectifier buzz", 0, 1, 0.01)
	_slider(atmosphere, "qsb", "Selective QSB depth", 0, 1, 0.01)
	_slider(atmosphere, "qsb_rate_hz", "QSB rate · Hz", 0.02, 2, 0.01)
	_slider(atmosphere, "heterodyne", "Off-frequency whistle", 0, 1, 0.01)
	_slider(atmosphere, "link_quality", "Orderwire quality", 0, 100, 1)
	_slider(atmosphere, "output_gain", "Output level", 0, 1, 0.01)
	var note := Label.new()
	note.text = "ORDERWIRE · quality + output\nAbove 40: gradual noise\n15–40: crackle & dropouts\nBelow 15: silence\n\nThe S-meter follows the carrier.\nIt cannot tell you the correct BFO."
	note.add_theme_color_override("font_color", Color("a7b5bb"))
	atmosphere.add_child(note)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	root.add_child(actions)
	var presets := OptionButton.new()
	presets.add_item("Choose a reception preset…")
	for preset in PRESETS:
		presets.add_item(preset.title)
	presets.item_selected.connect(func(index):
		if index > 0:
			receiver.apply_preset(PRESETS[index - 1])
			_sync_controls())
	actions.add_child(presets)
	_button(actions, "Synthetic source", _play_synthetic)
	_button(actions, "Open dry WAV…", func(): _dialog.popup_centered_ratio(0.7))
	_button(actions, "Stop", func(): receiver.stop())
	_button(actions, "Reset", _reset)
	_source = Label.new()
	_source.text = "SOURCE  /  synthetic harmonic syllables"
	_source.add_theme_color_override("font_color", Color("a7b5bb"))
	root.add_child(_source)
	_dialog = FileDialog.new()
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.filters = PackedStringArray(["*.wav ; Dry PCM WAV"])
	_dialog.file_selected.connect(func(path):
		if receiver.play_file(path, {}, "audition", true):
			_source.text = "SOURCE  /  user-selected dry WAV"
		else:
			_source.text = "Could not decode WAV. Use uncompressed 8/16-bit PCM.")
	add_child(_dialog)

func _section(parent: Node, heading: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)
	var label := Label.new()
	label.text = heading
	label.add_theme_color_override("font_color", Color("e8c783"))
	box.add_child(label)
	return box

func _slider(parent: Node, key: String, title: String, low: float, high: float, step: float) -> void:
	var label := Label.new()
	_labels[key] = label
	parent.add_child(label)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = receiver.parameters[key]
	slider.custom_minimum_size = Vector2(430, 18)
	_labels[key].text = "%s    %s" % [title, slider.value]
	slider.value_changed.connect(func(value):
		label.text = "%s    %s" % [title, value]
		receiver.set_parameters({key: value}))
	_sliders[key] = slider
	parent.add_child(slider)

func _check(parent: Node, key: String, title: String) -> void:
	var check := CheckBox.new()
	check.text = title
	check.button_pressed = receiver.parameters[key]
	check.toggled.connect(func(value): receiver.set_parameters({key: value}))
	_checkboxes[key] = check
	parent.add_child(check)

func _button(parent: Node, title: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)

func _change_mode(index: int) -> void:
	var mode := _mode.get_item_text(index)
	receiver.set_parameters({"mode": mode})

func _reset() -> void:
	var defaults: Resource = Showcase.preset({"title": "Default receiver", "settings": receiver.Tuning.DEFAULTS})
	defaults.seed_value = 1
	receiver.apply_preset(defaults)
	_showcase.selected = -1
	_showcase.text = "Choose an effect…"
	_hint.text = "Choose an effect to hear a controlled example, then explore the controls below."
	_play_synthetic()
	_sync_controls()

func _play_synthetic() -> void:
	receiver.play_samples(_demo_sources["synthetic"], true)
	_source.text = "SOURCE  /  synthetic harmonic syllables"

func _audition(index: int) -> void:
	var entry: Dictionary = Showcase.ENTRIES[index]
	# Replacement, rather than a patch, makes each example independent of prior edits.
	receiver.apply_preset(Showcase.preset(entry))
	receiver.play_samples(_demo_sources[entry.source], true)
	_showcase.select(index)
	_hint.text = entry.hint
	_source.text = "SOURCE  /  " + {"synthetic": "synthetic harmonic syllables", "tone": "1000 Hz test tone", "silence": "silence (receiver noise only)"}[entry.source]
	_sync_controls()

func _sync_controls() -> void:
	for key in _sliders:
		_sliders[key].value = receiver.parameters[key]
	for key in _checkboxes:
		_checkboxes[key].button_pressed = receiver.parameters[key]
	_mode.select(MODES.find(receiver.parameters.mode))
	_signal_mode.select(MODES.find(receiver.parameters.signal_mode))

func _update_status(p: Dictionary, m: Dictionary) -> void:
	var spec: Resource = receiver.Tuning.profile(p.mode)
	var band: Vector2 = spec.passband(p.cw_pitch_hz, p.bandwidth_hz)
	_status.text = "%s    |    %.0f–%.0f Hz    |    INTELLIGIBILITY %.0f%%    |    S %.0f%%" % [p.mode, band.x, band.y, m.intelligibility * 100, m.carrier * 100]
	_meter.value = m.carrier
