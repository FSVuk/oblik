class_name PaletteDock
extends PanelContainer
## Material palette generated from materials.json (CLAUDE.md §7.1). M2: rows
## are clickable, the first ten non-deprecated materials wear their 1-0 hotkey
## badge, and the selected material is highlighted. Deprecated entries stay
## visible but dimmed and unbound (IDs are forever). Layout is owned by the
## RightDock container.

signal material_clicked(id: int)

var _rows: VBoxContainer
var _selected_id: int = -1
var _row_buttons: Dictionary = {}  # id -> Button


func _ready() -> void:
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 2)
	margin.add_child(_rows)


func rebuild(defs: Array[MaterialDef], registry: MaterialsRegistry,
		hotkey_slots: Array[MaterialDef]) -> void:
	for child: Node in _rows.get_children():
		child.queue_free()
	_row_buttons.clear()

	var header := Label.new()
	header.text = "Materials — hot-reloads from materials.json"
	header.add_theme_font_size_override("font_size", 12)
	header.modulate = Color(1, 1, 1, 0.75)
	_rows.add_child(header)

	var hotkey_of: Dictionary = {}
	for slot: int in hotkey_slots.size():
		hotkey_of[hotkey_slots[slot].id] = "1234567890"[slot]

	for def: MaterialDef in defs:
		var row := Button.new()
		row.flat = true
		row.focus_mode = Control.FOCUS_NONE
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var key_hint: String = ""
		if hotkey_of.has(def.id):
			key_hint = " · hotkey %s" % hotkey_of[def.id]
		row.tooltip_text = "Paint with %s (id %d)%s — click selects it and opens Paint mode%s" % [
			def.name, def.id, key_hint, " · DEPRECATED" if def.is_deprecated() else ""]
		row.pressed.connect(func() -> void: material_clicked.emit(def.id))
		_rows.add_child(row)
		_row_buttons[def.id] = row

		var content := HBoxContainer.new()
		content.add_theme_constant_override("separation", 8)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(content)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 4.0

		var key_label := Label.new()
		key_label.text = str(hotkey_of.get(def.id, " "))
		key_label.custom_minimum_size = Vector2(14, 0)
		key_label.add_theme_font_size_override("font_size", 12)
		key_label.modulate = Color(1.0, 0.9, 0.55, 0.9)
		content.add_child(key_label)

		var swatch := TextureRect.new()
		swatch.custom_minimum_size = Vector2(22, 22)
		swatch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		swatch.stretch_mode = TextureRect.STRETCH_SCALE
		swatch.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		swatch.texture = registry.get_albedo_texture(def.id)
		content.add_child(swatch)

		var name_label := Label.new()
		name_label.text = "%d  %s" % [def.id, def.name]
		content.add_child(name_label)

		var cost_label := Label.new()
		cost_label.text = "cost %.1f" % def.movement_cost
		cost_label.add_theme_font_size_override("font_size", 11)
		cost_label.modulate = Color(1, 1, 1, 0.55)
		content.add_child(cost_label)

		if def.is_deprecated():
			row.modulate = Color(1, 1, 1, 0.35)

		# Button min size must contain the manually-parented content row.
		row.custom_minimum_size = Vector2(0, 26)

	set_selection(_selected_id)


func set_selection(id: int) -> void:
	_selected_id = id
	for row_id: int in _row_buttons.keys():
		var row: Button = _row_buttons[row_id]
		if row_id == id:
			row.self_modulate = Color(1.6, 1.5, 1.0)
		else:
			row.self_modulate = Color.WHITE
