class_name MaterialManager
extends PanelContainer
## Material Manager (CLAUDE.md §9 M2): the primary create/edit path for
## materials. Edits the def selected in the palette, writes materials.json via
## the registry (hand-editing stays equally valid — same load path), copies
## picked textures into the world dir, and deprecates by tag. IDs are never
## reused (§7.1). Field edits apply on commit — no Save button to forget.

signal changed_selection_request(id: int)

var _registry: MaterialsRegistry = null
var _def: MaterialDef = null

var _header: Label
var _name_edit: LineEdit
var _albedo_label: Label
var _normal_label: Label
var _uv_spin: SpinBox
var _cost_spin: SpinBox
var _tags_edit: LineEdit
var _deprecate_button: Button
var _file_dialog: FileDialog
var _picking_normal: bool = false


func setup(registry: MaterialsRegistry) -> void:
	_registry = registry


func _ready() -> void:
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	box.add_child(title_row)
	var title := Label.new()
	title.text = "Material Manager"
	title.add_theme_font_size_override("font_size", 14)
	title_row.add_child(title)
	var new_button := Button.new()
	new_button.text = "+ New"
	new_button.tooltip_text = "Create a material on the next free ID (0-31) — IDs are forever, never reused"
	new_button.focus_mode = Control.FOCUS_NONE
	new_button.pressed.connect(_on_new_pressed)
	title_row.add_child(new_button)

	_header = Label.new()
	_header.add_theme_font_size_override("font_size", 12)
	_header.modulate = Color(1, 1, 1, 0.75)
	box.add_child(_header)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "name"
	_name_edit.tooltip_text = "Material name — applies on Enter or when the field loses focus"
	_name_edit.text_submitted.connect(func(_t: String) -> void: _commit())
	_name_edit.focus_exited.connect(_commit)
	box.add_child(_name_edit)

	_albedo_label = _add_texture_row(box, "albedo", func() -> void:
		_picking_normal = false
		_file_dialog.popup_centered_ratio(0.6))
	_normal_label = _add_texture_row(box, "normal", func() -> void:
		_picking_normal = true
		_file_dialog.popup_centered_ratio(0.6))

	var uv_row := HBoxContainer.new()
	uv_row.add_theme_constant_override("separation", 8)
	box.add_child(uv_row)
	uv_row.add_child(_make_field_label("uv_scale"))
	_uv_spin = SpinBox.new()
	_uv_spin.min_value = 0.001
	_uv_spin.max_value = 2.0
	_uv_spin.step = 0.005
	_uv_spin.tooltip_text = "Texture repeat scale — smaller = larger texels on the ground"
	_uv_spin.value_changed.connect(func(_v: float) -> void: _commit())
	uv_row.add_child(_uv_spin)
	uv_row.add_child(_make_field_label("movement_cost"))
	_cost_spin = SpinBox.new()
	_cost_spin.min_value = 0.0
	_cost_spin.max_value = 100.0
	_cost_spin.step = 0.1
	_cost_spin.tooltip_text = "Gameplay movement cost — exported to the sim in the bundle"
	_cost_spin.value_changed.connect(func(_v: float) -> void: _commit())
	uv_row.add_child(_cost_spin)

	var tags_row := HBoxContainer.new()
	tags_row.add_theme_constant_override("separation", 8)
	box.add_child(tags_row)
	tags_row.add_child(_make_field_label("tags"))
	_tags_edit = LineEdit.new()
	_tags_edit.placeholder_text = "comma, separated"
	_tags_edit.tooltip_text = "Gameplay tags, comma-separated (e.g. road) — deprecation is the button, not a tag you type"
	_tags_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tags_edit.text_submitted.connect(func(_t: String) -> void: _commit())
	_tags_edit.focus_exited.connect(_commit)
	tags_row.add_child(_tags_edit)
	_deprecate_button = Button.new()
	_deprecate_button.tooltip_text = "Retire this ID (hidden from hotkeys, dimmed in palette) — reversible, the ID stays occupied forever"
	_deprecate_button.focus_mode = Control.FOCUS_NONE
	_deprecate_button.pressed.connect(_on_deprecate_pressed)
	tags_row.add_child(_deprecate_button)

	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.use_native_dialog = true
	_file_dialog.filters = ["*.png,*.jpg,*.jpeg,*.webp,*.exr,*.dds ; Textures"]
	_file_dialog.file_selected.connect(_on_file_picked)
	add_child(_file_dialog)

	show_material(null)


func _add_texture_row(parent: Control, label_text: String, on_browse: Callable) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	row.add_child(_make_field_label(label_text))
	var path_label := Label.new()
	path_label.text = "—"
	path_label.clip_text = true
	path_label.custom_minimum_size = Vector2(170, 0)
	path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_label.add_theme_font_size_override("font_size", 11)
	row.add_child(path_label)
	var browse := Button.new()
	browse.text = "Browse…"
	browse.focus_mode = Control.FOCUS_NONE
	browse.pressed.connect(on_browse)
	row.add_child(browse)
	return path_label


func _make_field_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.modulate = Color(1, 1, 1, 0.7)
	return label


## Bind the editor to a material (or none). Field values load without commits.
func show_material(def: MaterialDef) -> void:
	_def = def
	var editable: bool = def != null
	for control: Control in [_name_edit, _uv_spin, _cost_spin, _tags_edit, _deprecate_button]:
		control.visible = editable or control == _name_edit
	if not editable:
		_header.text = "select a material in the palette above"
		_name_edit.visible = false
		_albedo_label.get_parent().visible = false
		_normal_label.get_parent().visible = false
		return
	_albedo_label.get_parent().visible = true
	_normal_label.get_parent().visible = true
	_header.text = "editing  %d · %s%s" % [
		def.id, def.name, "  (deprecated)" if def.is_deprecated() else ""]
	_name_edit.text = def.name
	_albedo_label.text = def.albedo if not def.albedo.is_empty() else "—"
	_normal_label.text = def.normal if not def.normal.is_empty() else "—"
	_uv_spin.set_value_no_signal(def.uv_scale)
	_cost_spin.set_value_no_signal(def.movement_cost)
	var user_tags: PackedStringArray = def.tags.duplicate()
	var dep_idx: int = user_tags.find(MaterialDef.DEPRECATED_TAG)
	if dep_idx >= 0:
		user_tags.remove_at(dep_idx)
	_tags_edit.text = ", ".join(user_tags)
	_deprecate_button.text = "Undeprecate" if def.is_deprecated() else "Deprecate"


func _commit() -> void:
	if _def == null:
		return
	var new_name: String = _name_edit.text.strip_edges()
	if not new_name.is_empty():
		_def.name = new_name
	_def.uv_scale = _uv_spin.value
	_def.movement_cost = _cost_spin.value
	var was_deprecated: bool = _def.is_deprecated()
	_def.tags = PackedStringArray()
	for tag: String in _tags_edit.text.split(",", false):
		var clean: String = tag.strip_edges()
		if not clean.is_empty() and clean != MaterialDef.DEPRECATED_TAG:
			_def.tags.append(clean)
	_def.set_deprecated(was_deprecated)
	var id: int = _def.id
	_registry.save_materials()
	# save_materials reloads; rebind to the fresh def instance.
	show_material(_registry.get_def(id))


func _on_new_pressed() -> void:
	var id: int = _registry.create_material()
	if id >= 0:
		changed_selection_request.emit(id)


func _on_deprecate_pressed() -> void:
	if _def == null:
		return
	_def.set_deprecated(not _def.is_deprecated())
	var id: int = _def.id
	_registry.save_materials()
	show_material(_registry.get_def(id))


func _on_file_picked(path: String) -> void:
	if _def == null:
		return
	var rel: String = _registry.import_texture(path)
	if rel.is_empty():
		return
	if _picking_normal:
		_def.normal = rel
	else:
		_def.albedo = rel
	var id: int = _def.id
	_registry.save_materials()
	show_material(_registry.get_def(id))
