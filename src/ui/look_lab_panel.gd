class_name LookLabPanel
extends PanelContainer
## Look Lab toggles — slimmed at the M4 UI restructure: just the three look
## switches, floating under the sub-bar, hidden by default and toggled from
## the mode bar's eye button. Vertex spacing froze at 1.0 m (M4) and its
## selector is gone; status readouts moved to the mode bar.

signal nearest_toggled(enabled: bool)
signal environment_toggled(enabled: bool)
signal fog_toggled(enabled: bool)

var _nearest_check: CheckBox
var _environment_check: CheckBox
var _fog_check: CheckBox


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(12, ModeBar.BAR_HEIGHT + 58)

	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Look Lab"
	title.add_theme_font_size_override("font_size", 14)
	box.add_child(title)

	_nearest_check = _add_check(box, "Nearest-neighbor filtering")
	_nearest_check.toggled.connect(func(on: bool) -> void: nearest_toggled.emit(on))
	_environment_check = _add_check(box, "Game environment")
	_environment_check.toggled.connect(func(on: bool) -> void: environment_toggled.emit(on))
	_fog_check = _add_check(box, "Fog")
	_fog_check.toggled.connect(func(on: bool) -> void: fog_toggled.emit(on))


func init_state(nearest: bool, environment_on: bool, fog_on: bool) -> void:
	_nearest_check.set_pressed_no_signal(nearest)
	_environment_check.set_pressed_no_signal(environment_on)
	_fog_check.set_pressed_no_signal(fog_on)


func current_state() -> Dictionary:
	return {
		"nearest": _nearest_check.button_pressed,
		"environment": _environment_check.button_pressed,
		"fog": _fog_check.button_pressed,
	}


func _add_check(parent: Control, label: String) -> CheckBox:
	var check := CheckBox.new()
	check.text = label
	parent.add_child(check)
	return check
