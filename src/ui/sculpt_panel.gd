class_name SculptPanel
extends PanelContainer
## Sculpt sub-bar: full-width strip under the mode bar (UI restructure,
## 2026-07-25). Tools + brush sliders only — global status lives in the mode
## bar, hotkey hints live in tooltips.

signal tool_selected(tool: TerrainEditorDriver.Tool)
signal size_changed(value: float)
signal strength_changed(value: float)
signal gamma_changed(value: float)

const TOOL_DEFS: Array = [
	[TerrainEditorDriver.Tool.RAISE, "H", "Raise"],
	[TerrainEditorDriver.Tool.LOWER, "J", "Lower"],
	[TerrainEditorDriver.Tool.SMOOTH, "K", "Smooth"],
	[TerrainEditorDriver.Tool.FLATTEN, "L", "Flatten"],
	[TerrainEditorDriver.Tool.MOUNTAIN, "M", "Mountains"],
]

var _tool_buttons: Dictionary = {}
var _size_slider: HSlider
var _strength_slider: HSlider
var _gamma_slider: HSlider
var _size_label: Label
var _strength_label: Label
var _gamma_label: Label


func _ready() -> void:
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_top = ModeBar.BAR_HEIGHT
	grow_vertical = Control.GROW_DIRECTION_END

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	add_child(row)

	var group := ButtonGroup.new()
	for def: Array in TOOL_DEFS:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.text = "%s %s" % [def[1], def[2]]
		button.tooltip_text = "%s — hotkey %s · LMB drag applies" % [def[2], def[1]]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: tool_selected.emit(def[0]))
		row.add_child(button)
		_tool_buttons[def[0]] = button

	row.add_child(VSeparator.new())
	_size_label = Label.new()
	_size_slider = _add_slider(row, _size_label, BrushState.SIZE_MIN, BrushState.SIZE_MAX,
		"Brush size — [ ] or wheel",
		func(v: float) -> void: size_changed.emit(v))
	_strength_label = Label.new()
	_strength_slider = _add_slider(row, _strength_label, BrushState.STRENGTH_MIN,
		BrushState.STRENGTH_MAX, "Strength — Shift+[ ] or Shift+wheel",
		func(v: float) -> void: strength_changed.emit(v))
	_gamma_label = Label.new()
	_gamma_slider = _add_slider(row, _gamma_label, BrushState.GAMMA_MIN, BrushState.GAMMA_MAX,
		"Falloff curve (gamma)",
		func(v: float) -> void: gamma_changed.emit(v))


func _add_slider(parent: Control, value_label: Label, minv: float, maxv: float,
		tip: String, on_changed: Callable) -> HSlider:
	value_label.custom_minimum_size = Vector2(104, 0)
	value_label.add_theme_font_size_override("font_size", 12)
	parent.add_child(value_label)
	var slider := HSlider.new()
	slider.min_value = minv
	slider.max_value = maxv
	slider.step = 0.01
	slider.custom_minimum_size = Vector2(140, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.tooltip_text = tip
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(on_changed)
	parent.add_child(slider)
	return slider


## Reflect state without re-emitting (hotkey- and load-driven updates).
func sync_brush(brush: BrushState) -> void:
	_size_slider.set_value_no_signal(brush.size)
	_strength_slider.set_value_no_signal(brush.strength)
	_gamma_slider.set_value_no_signal(brush.gamma)
	_size_label.text = "Size %.0f m" % brush.size
	_strength_label.text = "Str %.2f" % brush.strength
	_gamma_label.text = "Falloff %.2f" % brush.gamma


func sync_tool(tool: TerrainEditorDriver.Tool) -> void:
	var button: Button = _tool_buttons.get(tool)
	if button != null:
		button.set_pressed_no_signal(true)
