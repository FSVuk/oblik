class_name SculptPanel
extends PanelContainer
## Sculpt sub-bar: full-width strip under the mode bar (UI restructure,
## 2026-07-25). Tools + brush sliders only — global status lives in the mode
## bar, hotkey hints live in tooltips.

signal tool_selected(tool: TerrainEditorDriver.Tool)
signal size_changed(value: float)
signal strength_changed(value: float)
signal gamma_changed(value: float)
signal terrace_step_changed(value: float)
signal feather_width_changed(value: float)
signal feather_pressed

## Hotkey column empty = button-only tool (frozen table untouched).
const TOOL_DEFS: Array = [
	[TerrainEditorDriver.Tool.RAISE, "H", "Raise"],
	[TerrainEditorDriver.Tool.LOWER, "J", "Lower"],
	[TerrainEditorDriver.Tool.SMOOTH, "K", "Smooth"],
	[TerrainEditorDriver.Tool.FLATTEN, "L", "Flatten"],
	[TerrainEditorDriver.Tool.MOUNTAIN, "M", "Mountains"],
	[TerrainEditorDriver.Tool.RAMP, "", "Ramp"],
	[TerrainEditorDriver.Tool.TERRACE, "", "Terrace"],
	[TerrainEditorDriver.Tool.SHARPEN, "", "Sharpen"],
	[TerrainEditorDriver.Tool.BLEND, "", "Blend"],
]

const TOOL_TIPS: Dictionary = {
	TerrainEditorDriver.Tool.RAMP:
		"Ramp — click the start point, then the end point; terrain grades along the line (Esc cancels)",
	TerrainEditorDriver.Tool.TERRACE:
		"Terrace — quantize heights into flat benches (Step sets the bench height, size capped 128 m)",
	TerrainEditorDriver.Tool.SHARPEN:
		"Sharpen — re-crispen ridges and edges softened by smoothing (size capped 128 m)",
	TerrainEditorDriver.Tool.BLEND:
		"Blend — heavy wide smooth for stitching seams; the Feather button auto-blends a region's edges",
}

var _tool_buttons: Dictionary = {}
var _size_slider: HSlider
var _strength_slider: HSlider
var _gamma_slider: HSlider
var _size_label: Label
var _strength_label: Label
var _gamma_label: Label
var _terrace_row: HBoxContainer
var _terrace_spin: SpinBox
var _feather_row: HBoxContainer
var _feather_spin: SpinBox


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
		button.text = ("%s %s" % [def[1], def[2]]) if def[1] != "" else def[2]
		button.tooltip_text = TOOL_TIPS.get(def[0],
			"%s — hotkey %s · LMB drag applies" % [def[2], def[1]])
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

	_terrace_row = HBoxContainer.new()
	_terrace_row.add_theme_constant_override("separation", 4)
	row.add_child(_terrace_row)
	var step_label := Label.new()
	step_label.text = "Step"
	step_label.add_theme_font_size_override("font_size", 12)
	_terrace_row.add_child(step_label)
	_terrace_spin = SpinBox.new()
	_terrace_spin.min_value = 0.5
	_terrace_spin.max_value = 50.0
	_terrace_spin.step = 0.5
	_terrace_spin.value = 4.0
	_terrace_spin.tooltip_text = "Terrace bench height (m)"
	_terrace_spin.value_changed.connect(func(v: float) -> void: terrace_step_changed.emit(v))
	_terrace_row.add_child(_terrace_spin)
	_terrace_row.visible = false

	_feather_row = HBoxContainer.new()
	_feather_row.add_theme_constant_override("separation", 4)
	row.add_child(_feather_row)
	_feather_spin = SpinBox.new()
	_feather_spin.min_value = 16.0
	_feather_spin.max_value = 256.0
	_feather_spin.step = 8.0
	_feather_spin.value = 64.0
	_feather_spin.tooltip_text = "Feather blend width (m each side of the seam)"
	_feather_spin.value_changed.connect(func(v: float) -> void: feather_width_changed.emit(v))
	_feather_row.add_child(_feather_spin)
	var feather_button := Button.new()
	feather_button.text = "Feather edges"
	feather_button.tooltip_text = "Auto-blend the region under the cursor against all its neighbors (undoable)"
	feather_button.focus_mode = Control.FOCUS_NONE
	feather_button.pressed.connect(func() -> void: feather_pressed.emit())
	_feather_row.add_child(feather_button)
	_feather_row.visible = false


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
	_terrace_row.visible = tool == TerrainEditorDriver.Tool.TERRACE
	_feather_row.visible = tool == TerrainEditorDriver.Tool.BLEND


func sync_tool_params(terrace_step: float, feather_width: float) -> void:
	_terrace_spin.set_value_no_signal(terrace_step)
	_feather_spin.set_value_no_signal(feather_width)
