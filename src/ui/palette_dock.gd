class_name PaletteDock
extends PanelContainer
## Read-only material palette generated from materials.json (CLAUDE.md §7.1).
## M0: displays id, swatch, name, movement_cost and rebuilds on hot-reload.
## Painting hotkeys and selection arrive with M2.

var _rows: VBoxContainer


func _ready() -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -12.0
	offset_right = -12.0
	offset_top = 12.0
	offset_bottom = 12.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_END

	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	margin.add_child(_rows)


func rebuild(defs: Array[MaterialDef], registry: MaterialsRegistry) -> void:
	for child: Node in _rows.get_children():
		child.queue_free()

	var header := Label.new()
	header.text = "Materials — hot-reloads from materials.json"
	header.add_theme_font_size_override("font_size", 12)
	header.modulate = Color(1, 1, 1, 0.75)
	_rows.add_child(header)

	for def: MaterialDef in defs:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var swatch := TextureRect.new()
		swatch.custom_minimum_size = Vector2(22, 22)
		swatch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		swatch.stretch_mode = TextureRect.STRETCH_SCALE
		swatch.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		swatch.texture = registry.get_albedo_texture(def.id)
		row.add_child(swatch)

		var name_label := Label.new()
		name_label.text = "%d  %s" % [def.id, def.name]
		if def.is_deprecated():
			name_label.modulate = Color(1, 1, 1, 0.4)
		row.add_child(name_label)

		var cost_label := Label.new()
		cost_label.text = "cost %.1f" % def.movement_cost
		cost_label.add_theme_font_size_override("font_size", 11)
		cost_label.modulate = Color(1, 1, 1, 0.55)
		row.add_child(cost_label)

		_rows.add_child(row)
