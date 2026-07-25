class_name LookLabPanel
extends PanelContainer
## Always-visible Look Lab controls (CLAUDE.md §9 M0, §2 no-modal-mazes):
## filtering / environment / fog toggles, the M0-only vertex-spacing selector,
## world info, FPS, and the control hints. Layout is built in code; the scene
## file stays a bare node.

signal nearest_toggled(enabled: bool)
signal environment_toggled(enabled: bool)
signal fog_toggled(enabled: bool)
signal spacing_selected(spacing: float)

const SPACINGS: Array[float] = [0.5, 1.0, 2.0]
const FPS_REFRESH: float = 0.25

var _nearest_check: CheckBox
var _environment_check: CheckBox
var _fog_check: CheckBox
var _spacing_option: OptionButton
var _info_label: Label
var _fps_label: Label
var _speed_label: Label
var _fps_accum: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(12, 12)

	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Zemljar — Look Lab"
	title.add_theme_font_size_override("font_size", 16)
	box.add_child(title)

	_nearest_check = _add_check(box, "Nearest-neighbor filtering")
	_nearest_check.toggled.connect(func(on: bool) -> void: nearest_toggled.emit(on))
	_environment_check = _add_check(box, "Game environment")
	_environment_check.toggled.connect(func(on: bool) -> void: environment_toggled.emit(on))
	_fog_check = _add_check(box, "Fog")
	_fog_check.toggled.connect(func(on: bool) -> void: fog_toggled.emit(on))

	var spacing_row := HBoxContainer.new()
	spacing_row.add_theme_constant_override("separation", 8)
	box.add_child(spacing_row)
	var spacing_label := Label.new()
	spacing_label.text = "Vertex spacing"
	spacing_row.add_child(spacing_label)
	_spacing_option = OptionButton.new()
	for s: float in SPACINGS:
		_spacing_option.add_item("%.1f m" % s)
	_spacing_option.item_selected.connect(
		func(index: int) -> void: spacing_selected.emit(SPACINGS[index]))
	spacing_row.add_child(_spacing_option)

	var spacing_note := Label.new()
	spacing_note.text = "look-test only — value freezes after M0"
	spacing_note.add_theme_font_size_override("font_size", 11)
	spacing_note.modulate = Color(1, 1, 1, 0.55)
	box.add_child(spacing_note)

	box.add_child(HSeparator.new())

	_info_label = _add_dim_label(box, "")
	_fps_label = _add_dim_label(box, "fps —")
	_speed_label = _add_dim_label(box, "")

	var hints := Label.new()
	hints.text = "RMB hold: fly · WASD + Space/C · Shift boost · wheel: speed"
	hints.add_theme_font_size_override("font_size", 11)
	hints.modulate = Color(1, 1, 1, 0.55)
	box.add_child(hints)


func init_state(nearest: bool, environment_on: bool, fog_on: bool, spacing: float) -> void:
	_nearest_check.set_pressed_no_signal(nearest)
	_environment_check.set_pressed_no_signal(environment_on)
	_fog_check.set_pressed_no_signal(fog_on)
	var index: int = SPACINGS.find(spacing)
	_spacing_option.select(index if index >= 0 else 1)


func current_state() -> Dictionary:
	return {
		"nearest": _nearest_check.button_pressed,
		"environment": _environment_check.button_pressed,
		"fog": _fog_check.button_pressed,
		"spacing": SPACINGS[maxi(_spacing_option.selected, 0)],
	}


func set_world_info(text: String) -> void:
	_info_label.text = text


func set_camera_speed(speed: float) -> void:
	_speed_label.text = "camera speed %.0f m/s" % speed


func _process(delta: float) -> void:
	_fps_accum += delta
	if _fps_accum >= FPS_REFRESH:
		_fps_accum = 0.0
		_fps_label.text = "fps %d" % roundi(Engine.get_frames_per_second())


func _add_check(parent: Control, label: String) -> CheckBox:
	var check := CheckBox.new()
	check.text = label
	parent.add_child(check)
	return check


func _add_dim_label(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.modulate = Color(1, 1, 1, 0.75)
	parent.add_child(label)
	return label
