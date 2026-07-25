class_name SculptPanel
extends PanelContainer
## Always-visible sculpt controls (CLAUDE.md §2 no-modal-mazes): tool buttons
## with their hotkeys, size/strength/falloff sliders, undo depth and save state.
## Anchored bottom-left so it never collides with the Look Lab panel above.

signal tool_selected(tool: TerrainEditorDriver.SculptTool)
signal size_changed(value: float)
signal strength_changed(value: float)
signal gamma_changed(value: float)

const TOOL_DEFS: Array = [
	[TerrainEditorDriver.SculptTool.RAISE, "H", "Raise"],
	[TerrainEditorDriver.SculptTool.LOWER, "J", "Lower"],
	[TerrainEditorDriver.SculptTool.SMOOTH, "K", "Smooth"],
	[TerrainEditorDriver.SculptTool.FLATTEN, "L", "Flatten"],
	[TerrainEditorDriver.SculptTool.MOUNTAIN, "M", "Mountains"],
]

var _tool_buttons: Dictionary = {}  # SculptTool -> Button
var _size_slider: HSlider
var _strength_slider: HSlider
var _gamma_slider: HSlider
var _size_label: Label
var _strength_label: Label
var _gamma_label: Label
var _history_label: Label
var _dirty_label: Label


func _ready() -> void:
	anchor_left = 0.0
	anchor_right = 0.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 12.0
	offset_right = 12.0
	offset_top = -12.0
	offset_bottom = -12.0
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_BEGIN

	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Sculpt"
	title.add_theme_font_size_override("font_size", 16)
	box.add_child(title)

	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 4)
	box.add_child(tools)
	var group := ButtonGroup.new()
	for def: Array in TOOL_DEFS:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.text = "%s %s" % [def[1], def[2]]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: tool_selected.emit(def[0]))
		tools.add_child(button)
		_tool_buttons[def[0]] = button

	_size_label = Label.new()
	_size_slider = _add_slider(box, _size_label, BrushState.SIZE_MIN, BrushState.SIZE_MAX,
		func(v: float) -> void: size_changed.emit(v))
	_strength_label = Label.new()
	_strength_slider = _add_slider(box, _strength_label, BrushState.STRENGTH_MIN,
		BrushState.STRENGTH_MAX, func(v: float) -> void: strength_changed.emit(v))
	_gamma_label = Label.new()
	_gamma_slider = _add_slider(box, _gamma_label, BrushState.GAMMA_MIN, BrushState.GAMMA_MAX,
		func(v: float) -> void: gamma_changed.emit(v))

	box.add_child(HSeparator.new())
	var status := HBoxContainer.new()
	status.add_theme_constant_override("separation", 12)
	box.add_child(status)
	_history_label = Label.new()
	_history_label.add_theme_font_size_override("font_size", 12)
	_history_label.modulate = Color(1, 1, 1, 0.75)
	status.add_child(_history_label)
	_dirty_label = Label.new()
	_dirty_label.add_theme_font_size_override("font_size", 12)
	status.add_child(_dirty_label)

	var hints := Label.new()
	hints.text = "LMB: sculpt · [ ]: size · Shift+[ ]: strength · wheel: size · Ctrl+Z/Y: undo/redo · Ctrl+S: save"
	hints.add_theme_font_size_override("font_size", 11)
	hints.modulate = Color(1, 1, 1, 0.55)
	box.add_child(hints)

	set_history(0, 0, 32)
	set_dirty(false)


func _add_slider(parent: Control, value_label: Label, minv: float, maxv: float,
		on_changed: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	value_label.custom_minimum_size = Vector2(150, 0)
	value_label.add_theme_font_size_override("font_size", 12)
	row.add_child(value_label)
	var slider := HSlider.new()
	slider.min_value = minv
	slider.max_value = maxv
	slider.step = 0.01
	slider.custom_minimum_size = Vector2(190, 0)
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(on_changed)
	row.add_child(slider)
	return slider


## Reflect state without re-emitting (hotkey- and load-driven updates).
func sync_brush(brush: BrushState) -> void:
	_size_slider.set_value_no_signal(brush.size)
	_strength_slider.set_value_no_signal(brush.strength)
	_gamma_slider.set_value_no_signal(brush.gamma)
	_size_label.text = "Size  %.0f m" % brush.size
	_strength_label.text = "Strength  %.2f" % brush.strength
	_gamma_label.text = "Falloff  %.2f" % brush.gamma


func sync_tool(tool: TerrainEditorDriver.SculptTool) -> void:
	var button: Button = _tool_buttons.get(tool)
	if button != null:
		button.set_pressed_no_signal(true)


func set_history(undo_count: int, _redo_count: int, cap: int) -> void:
	_history_label.text = "undo %d/%d" % [undo_count, cap]


func set_dirty(dirty: bool) -> void:
	if dirty:
		_dirty_label.text = "● unsaved"
		_dirty_label.modulate = Color(1.0, 0.8, 0.4)
	else:
		_dirty_label.text = "saved"
		_dirty_label.modulate = Color(0.6, 1.0, 0.6, 0.75)
