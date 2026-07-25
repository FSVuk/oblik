class_name ModeBar
extends PanelContainer
## The top toolbar (Alex, 2026-07-25): mode buttons with pixel icons, view
## toggles, Save/Export, and all global status readouts consolidated on the
## right. Pure mouse affordance — every frozen hotkey keeps working and is
## documented in the button tooltips.

signal mode_selected(mode: int)
signal top_down_pressed
signal look_lab_toggled(panel_visible: bool)
signal materials_toggled(dock_visible: bool)
signal map_toggled(map_visible: bool)
signal save_pressed
signal export_pressed

const BAR_HEIGHT: float = 42.0
const FPS_REFRESH: float = 0.25

var _mode_buttons: Dictionary = {}
var _top_down_button: Button
var _look_lab_button: Button
var _materials_button: Button
var _map_button: Button
var _dirty_label: Label
var _undo_label: Label
var _speed_label: Label
var _info_label: Label
var _fps_label: Label
var _fps_accum: float = 0.0


func _ready() -> void:
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_bottom = BAR_HEIGHT
	grow_vertical = Control.GROW_DIRECTION_END

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)

	var save := _tool_button(row, "save", "Save — write the world now (Ctrl+S)")
	save.pressed.connect(func() -> void: save_pressed.emit())
	var export := _tool_button(row, "export",
		"Export — write the sim bundle (height.exr, material_id.png, world_manifest.json)")
	export.pressed.connect(func() -> void: export_pressed.emit())

	row.add_child(VSeparator.new())
	_mode_buttons[0] = _tool_button(row, "sculpt", "Sculpt terrain (Tab)")
	_mode_buttons[1] = _tool_button(row, "paint", "Paint materials (Tab)")
	_mode_buttons[2] = _tool_button(row, "layout", "Layout — props & water (P)")
	_mode_buttons[3] = _tool_button(row, "pawn", "Pawns — walking scale probes, Kenshi-style")
	var group := ButtonGroup.new()
	for mode: int in _mode_buttons.keys():
		var button: Button = _mode_buttons[mode]
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(func() -> void: mode_selected.emit(mode))

	row.add_child(VSeparator.new())
	_top_down_button = _tool_button(row, "topdown", "Top-down view — ortho planning camera (O)")
	_top_down_button.toggle_mode = true
	_top_down_button.pressed.connect(func() -> void: top_down_pressed.emit())
	_look_lab_button = _tool_button(row, "looklab", "Look Lab — filtering / environment / fog toggles")
	_look_lab_button.toggle_mode = true
	_look_lab_button.toggled.connect(func(on: bool) -> void: look_lab_toggled.emit(on))
	_materials_button = _tool_button(row, "materials",
		"Materials — palette and Material Manager (auto-opens in Paint mode)")
	_materials_button.toggle_mode = true
	_materials_button.toggled.connect(func(on: bool) -> void: materials_toggled.emit(on))
	_map_button = _tool_button(row, "map", "World map — region grid, click to jump")
	_map_button.toggle_mode = true
	_map_button.toggled.connect(func(on: bool) -> void: map_toggled.emit(on))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_dirty_label = _status_label(row, "")
	_undo_label = _status_label(row, "undo 0/32")
	_speed_label = _status_label(row, "")
	_info_label = _status_label(row, "")
	_fps_label = _status_label(row, "fps —")


## Icon-only (Alex, 2026-07-25): the name lives in the hover tooltip.
func _tool_button(parent: Control, icon_name: String, tip: String) -> Button:
	var button := Button.new()
	button.icon = IconFactory.get_icon(icon_name)
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	parent.add_child(button)
	return button


func _status_label(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.modulate = Color(1, 1, 1, 0.85)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_child(label)
	parent.add_child(pad)
	return label


func sync_mode(mode: int) -> void:
	var button: Button = _mode_buttons.get(mode)
	if button != null:
		button.set_pressed_no_signal(true)


func sync_top_down(on: bool) -> void:
	_top_down_button.set_pressed_no_signal(on)


func sync_look_lab(panel_visible: bool) -> void:
	_look_lab_button.set_pressed_no_signal(panel_visible)


func sync_materials(dock_visible: bool) -> void:
	_materials_button.set_pressed_no_signal(dock_visible)


func sync_map(map_visible: bool) -> void:
	_map_button.set_pressed_no_signal(map_visible)


func set_history(undo_count: int, _redo: int, cap: int) -> void:
	_undo_label.text = "undo %d/%d" % [undo_count, cap]


func set_dirty(dirty: bool) -> void:
	_dirty_label.text = "● unsaved" if dirty else "saved"
	_dirty_label.modulate = Color("b05a10") if dirty else Color("2e7d32")


func set_world_info(text: String) -> void:
	_info_label.text = text


func set_camera_speed(speed: float) -> void:
	_speed_label.text = "%.0f m/s" % speed


func _process(delta: float) -> void:
	_fps_accum += delta
	if _fps_accum >= FPS_REFRESH:
		_fps_accum = 0.0
		_fps_label.text = "fps %d" % roundi(Engine.get_frames_per_second())
