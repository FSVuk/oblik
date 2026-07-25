class_name Minimap
extends PanelContainer
## Region-occupancy minimap (CLAUDE.md §9 M3): top-down grid of active regions
## around the world's bounding box, camera marker with view direction,
## click-to-jump. Hosts the region create/delete buttons (delete confirms in
## main). Bottom-right, always visible (§2 no-modal-mazes).

signal jump_requested(world_target: Vector3)
signal create_region_requested
signal delete_region_requested
signal world_switch_requested(path: String)
signal new_world_requested
signal import_vz_requested
signal publish_requested
signal duplicate_world_requested
signal reset_world_requested

const MAP_PX: float = 200.0
const MIN_SPAN: int = 5
const REFRESH_SECONDS: float = 0.25

const COLOR_EMPTY := Color(1, 1, 1, 0.07)
const COLOR_OCCUPIED := Color(0.55, 0.65, 0.4, 0.85)
const COLOR_GRID := Color(1, 1, 1, 0.15)
const COLOR_CAMERA := Color(1.0, 0.9, 0.4)

var _terrain: Terrain3D = null
var _camera: Camera3D = null
var _map: Control = null
var _window_min: Vector2i = Vector2i.ZERO
var _window_size: Vector2i = Vector2i.ONE
var _world_select: OptionButton = null
var _publish_button: Button = null


func setup(terrain: Terrain3D, camera: Camera3D) -> void:
	_terrain = terrain
	_camera = camera


func _ready() -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -12.0
	offset_right = -12.0
	offset_top = -12.0
	offset_bottom = -12.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN

	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var header := Label.new()
	header.text = "World"
	header.add_theme_font_size_override("font_size", 12)
	header.modulate = Color(1, 1, 1, 0.75)
	box.add_child(header)

	_map = Control.new()
	_map.custom_minimum_size = Vector2(MAP_PX, MAP_PX)
	_map.draw.connect(_draw_map)
	_map.gui_input.connect(_on_map_input)
	box.add_child(_map)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 4)
	box.add_child(buttons)
	var create := Button.new()
	create.text = "+ region at cursor"
	create.tooltip_text = "Create a 1024 m region under the 3D cursor — works aiming at the void"
	create.focus_mode = Control.FOCUS_NONE
	create.pressed.connect(func() -> void: create_region_requested.emit())
	buttons.add_child(create)
	var remove := Button.new()
	remove.text = "− region at cursor"
	remove.tooltip_text = "Delete the region under the 3D cursor — confirms first, cannot be undone"
	remove.focus_mode = Control.FOCUS_NONE
	remove.pressed.connect(func() -> void: delete_region_requested.emit())
	buttons.add_child(remove)

	var hint := Label.new()
	hint.text = "click map: jump camera"
	hint.add_theme_font_size_override("font_size", 11)
	hint.modulate = Color(1, 1, 1, 0.55)
	box.add_child(hint)

	box.add_child(HSeparator.new())
	var worlds_header := Label.new()
	worlds_header.text = "Worlds"
	worlds_header.add_theme_font_size_override("font_size", 12)
	worlds_header.modulate = Color(1, 1, 1, 0.75)
	box.add_child(worlds_header)

	_world_select = OptionButton.new()
	_world_select.tooltip_text = "Active world — switching saves the current one first"
	_world_select.focus_mode = Control.FOCUS_NONE
	_world_select.item_selected.connect(func(index: int) -> void:
		world_switch_requested.emit(_world_select.get_item_metadata(index)))
	box.add_child(_world_select)

	var world_buttons := HBoxContainer.new()
	world_buttons.add_theme_constant_override("separation", 4)
	box.add_child(world_buttons)
	var new_button := Button.new()
	new_button.text = "New"
	new_button.tooltip_text = "Create an empty sandbox world in Zemljar-worlds"
	new_button.focus_mode = Control.FOCUS_NONE
	new_button.pressed.connect(func() -> void: new_world_requested.emit())
	world_buttons.add_child(new_button)
	var import_button := Button.new()
	import_button.text = "Import VZ"
	import_button.tooltip_text = "Copy the published Vanzemala world into a new sandbox"
	import_button.focus_mode = Control.FOCUS_NONE
	import_button.pressed.connect(func() -> void: import_vz_requested.emit())
	world_buttons.add_child(import_button)
	_publish_button = Button.new()
	_publish_button.text = "Publish"
	_publish_button.tooltip_text = "Replace the published Vanzemala world with this sandbox (backs up VZ first)"
	_publish_button.focus_mode = Control.FOCUS_NONE
	_publish_button.pressed.connect(func() -> void: publish_requested.emit())
	world_buttons.add_child(_publish_button)

	var world_buttons2 := HBoxContainer.new()
	world_buttons2.add_theme_constant_override("separation", 4)
	box.add_child(world_buttons2)
	var duplicate := Button.new()
	duplicate.text = "Duplicate"
	duplicate.tooltip_text = "Copy the active world into a new named sandbox"
	duplicate.focus_mode = Control.FOCUS_NONE
	duplicate.pressed.connect(func() -> void: duplicate_world_requested.emit())
	world_buttons2.add_child(duplicate)
	var reset := Button.new()
	reset.text = "Reset"
	reset.tooltip_text = "Wipe this world's terrain/props/water back to fresh hills — materials kept, backup rotated first, confirms"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void: reset_world_requested.emit())
	world_buttons2.add_child(reset)

	var timer := Timer.new()
	timer.wait_time = REFRESH_SECONDS
	timer.autostart = true
	timer.timeout.connect(func() -> void: _map.queue_redraw())
	add_child(timer)


## Rebuild the world dropdown; disables Publish when the active world IS VZ.
func set_worlds(worlds: Array[Dictionary], active_path: String) -> void:
	_world_select.clear()
	var active_index: int = -1
	for i: int in worlds.size():
		_world_select.add_item(worlds[i]["name"])
		_world_select.set_item_metadata(i, worlds[i]["path"])
		if WorldDirs.is_same_dir(worlds[i]["path"], active_path):
			active_index = i
	if active_index < 0:
		# Foreign path (e.g. a CI worlddir boot) — show it without pretending.
		_world_select.add_item("(current: %s)" % active_path.get_file())
		_world_select.set_item_metadata(_world_select.item_count - 1, active_path)
		active_index = _world_select.item_count - 1
	_world_select.select(active_index)
	var on_vz: bool = not worlds.is_empty() \
		and WorldDirs.is_same_dir(active_path, worlds[0]["path"])
	_publish_button.disabled = on_vz
	_publish_button.tooltip_text = (
		"Already on the published Vanzemala world — switch to a sandbox to publish"
		if on_vz else
		"Replace the published Vanzemala world with this sandbox (backs up VZ first)")


func _region_span() -> float:
	return float(_terrain.region_size) * _terrain.vertex_spacing


func _draw_map() -> void:
	if _terrain == null:
		return
	var locations: Array[Vector2i] = _terrain.data.get_region_locations()
	var lo := Vector2i(999999, 999999)
	var hi := Vector2i(-999999, -999999)
	for loc: Vector2i in locations:
		lo = Vector2i(mini(lo.x, loc.x), mini(lo.y, loc.y))
		hi = Vector2i(maxi(hi.x, loc.x), maxi(hi.y, loc.y))
	if locations.is_empty():
		lo = Vector2i.ZERO
		hi = Vector2i.ZERO
	lo -= Vector2i.ONE
	hi += Vector2i.ONE
	var span := Vector2i(hi.x - lo.x + 1, hi.y - lo.y + 1)
	if span.x < MIN_SPAN:
		hi.x += MIN_SPAN - span.x
	if span.y < MIN_SPAN:
		hi.y += MIN_SPAN - span.y
	_window_min = lo
	_window_size = Vector2i(hi.x - lo.x + 1, hi.y - lo.y + 1)

	var cell: float = MAP_PX / float(maxi(_window_size.x, _window_size.y))
	for y: int in _window_size.y:
		for x: int in _window_size.x:
			var rect := Rect2(x * cell, y * cell, cell - 1, cell - 1)
			var loc := Vector2i(_window_min.x + x, _window_min.y + y)
			_map.draw_rect(rect, COLOR_OCCUPIED if locations.has(loc) else COLOR_EMPTY)
			_map.draw_rect(rect, COLOR_GRID, false, 1.0)

	if _camera != null:
		var world_span: float = _region_span()
		var cam_cell := Vector2(
			(_camera.global_position.x / world_span) - float(_window_min.x),
			(_camera.global_position.z / world_span) - float(_window_min.y))
		var center: Vector2 = cam_cell * cell
		var yaw: float = _camera.rotation.y
		# Camera forward (-Z rotated by yaw) mapped to map axes (x → east, y → south).
		var fwd := Vector2(-sin(yaw), -cos(yaw))
		var side := Vector2(-fwd.y, fwd.x)
		_map.draw_colored_polygon(PackedVector2Array([
			center + fwd * 7.0,
			center - fwd * 3.0 + side * 4.0,
			center - fwd * 3.0 - side * 4.0,
		]), COLOR_CAMERA)


func _on_map_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var cell: float = MAP_PX / float(maxi(_window_size.x, _window_size.y))
	var loc := Vector2i(
		_window_min.x + int(mb.position.x / cell),
		_window_min.y + int(mb.position.y / cell))
	var span: float = _region_span()
	jump_requested.emit(Vector3(
		(float(loc.x) + 0.5) * span, 0.0, (float(loc.y) + 0.5) * span))
