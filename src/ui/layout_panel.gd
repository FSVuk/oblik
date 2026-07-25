class_name LayoutPanel
extends PanelContainer
## Layout sub-bar: full-width strip under the mode bar. Kind buttons +
## selection readout + water sizing — status in the mode bar, hints in tooltips.

signal kind_selected(kind: int)
signal water_size_changed(size: Vector2)
signal water_surface_changed(surface_y: float)
signal prop_position_changed(position: Vector3)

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
var _prop_row: HBoxContainer
var _px_spin: SpinBox
var _py_spin: SpinBox
var _pz_spin: SpinBox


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

	var tips: Dictionary = {
		LayoutMode.Kind.PERSON: "1.8 m reference person — hotkey H",
		LayoutMode.Kind.HUT: "Hut — hotkey J",
		LayoutMode.Kind.HALL: "Long hall — hotkey K",
		LayoutMode.Kind.TOWER: "Tower — hotkey L",
		LayoutMode.Kind.WATER: "Water volume — hotkey M",
	}
	var group := ButtonGroup.new()
	for def: Array in KIND_DEFS:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.text = "%s %s" % [def[1], def[2]]
		button.tooltip_text = "%s · LMB places · click a model to select · Space cycles the gizmo" % tips[def[0]]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: kind_selected.emit(def[0]))
		row.add_child(button)
		_kind_buttons[def[0]] = button

	row.add_child(VSeparator.new())
	_selection_label = Label.new()
	_selection_label.add_theme_font_size_override("font_size", 12)
	_selection_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_selection_label.clip_text = true
	row.add_child(_selection_label)

	_water_row = HBoxContainer.new()
	_water_row.add_theme_constant_override("separation", 4)
	row.add_child(_water_row)
	_width_spin = _add_spin(_water_row, "w", 1.0, 4096.0, 1.0, "Water width in meters (X)",
		func(_v: float) -> void: water_size_changed.emit(Vector2(_width_spin.value, _length_spin.value)))
	_length_spin = _add_spin(_water_row, "l", 1.0, 4096.0, 1.0, "Water length in meters (Z)",
		func(_v: float) -> void: water_size_changed.emit(Vector2(_width_spin.value, _length_spin.value)))
	_surface_spin = _add_spin(_water_row, "y", -500.0, 2000.0, 0.05,
		"Surface height in meters — [ ]/wheel also steps it",
		func(v: float) -> void: water_surface_changed.emit(v))
	_water_row.visible = false

	_prop_row = HBoxContainer.new()
	_prop_row.add_theme_constant_override("separation", 4)
	row.add_child(_prop_row)
	var emit_pos := func(_v: float) -> void:
		prop_position_changed.emit(Vector3(_px_spin.value, _py_spin.value, _pz_spin.value))
	_px_spin = _add_spin(_prop_row, "x", -4096.0, 36864.0, 0.1,
		"Prop position X (m) — manual entry; the gizmo follows", emit_pos)
	_py_spin = _add_spin(_prop_row, "y", -4096.0, 36864.0, 0.1,
		"Prop position Y (m) — height; placement snaps to ground, this frees it", emit_pos)
	_pz_spin = _add_spin(_prop_row, "z", -4096.0, 36864.0, 0.1,
		"Prop position Z (m) — manual entry; the gizmo follows", emit_pos)
	_prop_row.visible = false

	show_selection_none()


func _add_spin(parent: Control, label_text: String, minv: float, maxv: float,
		step: float, tip: String, on_changed: Callable) -> SpinBox:
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 12)
	label.modulate = Color(1, 1, 1, 0.7)
	parent.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = minv
	spin.max_value = maxv
	spin.step = step
	spin.tooltip_text = tip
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
	_prop_row.visible = false


func show_prop_selection(prop: Dictionary, index: int, gizmo_hint: String) -> void:
	var rot: Vector3 = prop["rotation"]
	var pos: Vector3 = prop["position"]
	_selection_label.text = "selected  %s #%d · rot (%.0f, %.0f, %.0f)° · ×%.2f    %s" % [
		prop["shape"], index,
		rad_to_deg(rot.x), rad_to_deg(rot.y), rad_to_deg(rot.z),
		prop["scale"], gizmo_hint]
	_water_row.visible = false
	_prop_row.visible = true
	_px_spin.set_value_no_signal(pos.x)
	_py_spin.set_value_no_signal(pos.y)
	_pz_spin.set_value_no_signal(pos.z)


func show_water_selection(volume: Dictionary, index: int, gizmo_hint: String) -> void:
	var size: Vector2 = volume["size"]
	_selection_label.text = "selected  water #%d    %s" % [index, gizmo_hint]
	_prop_row.visible = false
	_water_row.visible = true
	_width_spin.set_value_no_signal(size.x)
	_length_spin.set_value_no_signal(size.y)
	_surface_spin.set_value_no_signal(volume["surface_y"])
