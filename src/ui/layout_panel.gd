class_name LayoutPanel
extends PanelContainer
## Bottom-left panel for Layout mode (P): the §7.5 kit + water volume kinds,
## current selection readout, and water sizing spinners. Swaps places with the
## sculpt/material panels.

signal kind_selected(kind: int)
signal water_size_changed(size: Vector2)
signal water_surface_changed(surface_y: float)

const KIND_DEFS: Array = [
	[LayoutMode.Kind.PERSON, "H", "Person"],
	[LayoutMode.Kind.HUT, "J", "Hut"],
	[LayoutMode.Kind.HALL, "K", "Hall"],
	[LayoutMode.Kind.TOWER, "L", "Tower"],
	[LayoutMode.Kind.WATER, "M", "Water"],
]

var _kind_buttons: Dictionary = {}
var _selection_label: Label
var _water_row: HBoxContainer
var _width_spin: SpinBox
var _length_spin: SpinBox
var _surface_spin: SpinBox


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
	title.text = "Layout — props & water"
	title.add_theme_font_size_override("font_size", 16)
	box.add_child(title)

	var kinds := HBoxContainer.new()
	kinds.add_theme_constant_override("separation", 4)
	box.add_child(kinds)
	var group := ButtonGroup.new()
	for def: Array in KIND_DEFS:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.text = "%s %s" % [def[1], def[2]]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: kind_selected.emit(def[0]))
		kinds.add_child(button)
		_kind_buttons[def[0]] = button

	_selection_label = Label.new()
	_selection_label.add_theme_font_size_override("font_size", 12)
	_selection_label.modulate = Color(1, 1, 1, 0.8)
	box.add_child(_selection_label)

	_water_row = HBoxContainer.new()
	_water_row.add_theme_constant_override("separation", 8)
	box.add_child(_water_row)
	_width_spin = _add_spin(_water_row, "width", 1.0, 4096.0, 1.0,
		func(_v: float) -> void: water_size_changed.emit(Vector2(_width_spin.value, _length_spin.value)))
	_length_spin = _add_spin(_water_row, "length", 1.0, 4096.0, 1.0,
		func(_v: float) -> void: water_size_changed.emit(Vector2(_width_spin.value, _length_spin.value)))
	_surface_spin = _add_spin(_water_row, "surface y", -500.0, 2000.0, 0.05,
		func(v: float) -> void: water_surface_changed.emit(v))
	_water_row.visible = false

	var hints := Label.new()
	hints.text = "LMB: place / click model: select · Space: gizmo mode · Del: delete · Esc: deselect · [ ]/wheel: rotate (Shift: scale) · P/Tab: leave"
	hints.add_theme_font_size_override("font_size", 11)
	hints.modulate = Color(1, 1, 1, 0.55)
	box.add_child(hints)

	show_selection_none()


func _add_spin(parent: Control, label_text: String, minv: float, maxv: float,
		step: float, on_changed: Callable) -> SpinBox:
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 12)
	label.modulate = Color(1, 1, 1, 0.7)
	parent.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = minv
	spin.max_value = maxv
	spin.step = step
	spin.value_changed.connect(on_changed)
	parent.add_child(spin)
	return spin


func sync_kind(kind: int) -> void:
	var button: Button = _kind_buttons.get(kind)
	if button != null:
		button.set_pressed_no_signal(true)


func show_selection_none() -> void:
	_selection_label.text = "nothing selected — click a model, or Ctrl+LMB picks the nearest"
	_water_row.visible = false


func show_prop_selection(prop: Dictionary, index: int, gizmo_hint: String) -> void:
	var rot: Vector3 = prop["rotation"]
	_selection_label.text = "selected  %s #%d · rot (%.0f, %.0f, %.0f)° · ×%.2f    %s" % [
		prop["shape"], index,
		rad_to_deg(rot.x), rad_to_deg(rot.y), rad_to_deg(rot.z),
		prop["scale"], gizmo_hint]
	_water_row.visible = false


func show_water_selection(volume: Dictionary, index: int, gizmo_hint: String) -> void:
	var size: Vector2 = volume["size"]
	_selection_label.text = "selected  water #%d    %s" % [index, gizmo_hint]
	_water_row.visible = true
	_width_spin.set_value_no_signal(size.x)
	_length_spin.set_value_no_signal(size.y)
	_surface_spin.set_value_no_signal(volume["surface_y"])
