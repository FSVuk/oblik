class_name MaterialMode
extends Node
## Material mode (CLAUDE.md §9 M2): base painting, overlay spray with blend,
## and the color-tint brush. Same layering rules as SculptMode: everything
## routes through the driver, undo snapshots the control map (paint/spray) or
## color map (tint), one map type per stroke (§8).
##
## Frozen-track bindings (freeze at end of M2), inert while RMB-flying:
## H paint base, J spray overlay, K tint (Ctrl+drag erases tint);
## 1-0 select the first ten non-deprecated materials; [ ] size,
## Shift+[ ] strength; wheel when not flying = size (Shift: strength).

signal tool_changed(tool: TerrainEditorDriver.Tool)
signal material_selected(id: int)
signal void_clicked

const SIZE_STEP: float = 1.12
const STRENGTH_STEP: float = 1.12
const NO_HIT_THRESHOLD: float = 3.0e38
const CAPTURE_MARGIN: float = 1.3

const NUMBER_KEYS: Array = [
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0,
]

var _terrain: Terrain3D = null
var _camera: FlyCamera = null
var _brush: BrushState = null
var _driver: TerrainEditorDriver = null
var _history: StrokeHistory = null
var _ring: CursorRing = null
var _registry: MaterialsRegistry = null

var _active: bool = false
var _hit: Vector3 = Vector3.ZERO
var _hit_valid: bool = false
var _stroking: bool = false
var _tool: TerrainEditorDriver.Tool = TerrainEditorDriver.Tool.PAINT_BASE
var _selected_id: int = 0


func setup(terrain: Terrain3D, camera: FlyCamera, brush: BrushState,
		driver: TerrainEditorDriver, history: StrokeHistory, ring: CursorRing,
		registry: MaterialsRegistry) -> void:
	_terrain = terrain
	_camera = camera
	_brush = brush
	_driver = driver
	_history = history
	_ring = ring
	_registry = registry


## World switch (M5): reassign refs ONLY — never re-run setup() (it connects).
## The registry is recreated per world, so it must be re-handed too.
func retarget(terrain: Terrain3D, registry: MaterialsRegistry) -> void:
	if _stroking:
		_end_stroke()
	_terrain = terrain
	_registry = registry


func set_active(active: bool) -> void:
	if _active == active:
		return
	if _stroking:
		_end_stroke()
	_active = active
	if _active:
		_driver.set_brush(_brush)
		_driver.set_tool(_tool)
		_driver.set_selected_material(_selected_id)


func get_brush() -> BrushState:
	return _brush


func get_tool() -> TerrainEditorDriver.Tool:
	return _tool


func get_selected_id() -> int:
	return _selected_id


func select_tool(tool: TerrainEditorDriver.Tool) -> void:
	if _stroking:
		_end_stroke()
	_tool = tool
	if _active:
		_driver.set_tool(tool)
	tool_changed.emit(tool)


func select_material(id: int) -> void:
	_selected_id = clampi(id, 0, MaterialDef.MAX_ID)
	if _active:
		_driver.set_selected_material(_selected_id)
	material_selected.emit(_selected_id)


## First ten non-deprecated materials in palette (id) order — the 1-0 hotkey row.
func hotkey_materials() -> Array[MaterialDef]:
	var out: Array[MaterialDef] = []
	for def: MaterialDef in _registry.get_defs():
		if def.is_deprecated():
			continue
		out.append(def)
		if out.size() == NUMBER_KEYS.size():
			break
	return out


func _unhandled_input(event: InputEvent) -> void:
	if not _active or _terrain == null:
		return
	if event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event)


func _handle_key(key: InputEventKey) -> void:
	if not key.pressed or key.ctrl_pressed:
		return
	if _camera.is_flying():
		return
	if key.echo:
		if key.physical_keycode == KEY_BRACKETLEFT or key.physical_keycode == KEY_BRACKETRIGHT:
			_handle_bracket(key)
		return
	var number_index: int = NUMBER_KEYS.find(key.physical_keycode)
	if number_index >= 0:
		var slots: Array[MaterialDef] = hotkey_materials()
		if number_index < slots.size():
			select_material(slots[number_index].id)
		get_viewport().set_input_as_handled()
		return
	match key.physical_keycode:
		KEY_H:
			select_tool(TerrainEditorDriver.Tool.PAINT_BASE)
		KEY_J:
			select_tool(TerrainEditorDriver.Tool.SPRAY_OVERLAY)
		KEY_K:
			select_tool(TerrainEditorDriver.Tool.TINT)
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
			_handle_bracket(key)


func _handle_bracket(key: InputEventKey) -> void:
	var up: bool = key.physical_keycode == KEY_BRACKETRIGHT
	var factor: float = SIZE_STEP if up else 1.0 / SIZE_STEP
	if key.shift_pressed:
		_brush.scale_strength(factor)
	else:
		_brush.scale_size(factor)
	get_viewport().set_input_as_handled()


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if _camera.is_flying():
		if _stroking:
			_end_stroke()
		return
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if _hit_valid:
					_begin_stroke(mb.ctrl_pressed)
				else:
					void_clicked.emit()
			elif _stroking:
				_end_stroke()
			get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				_wheel_adjust(mb.shift_pressed, true)
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				_wheel_adjust(mb.shift_pressed, false)


func _wheel_adjust(strength: bool, up: bool) -> void:
	var factor: float = (STRENGTH_STEP if up else 1.0 / STRENGTH_STEP)
	if strength:
		_brush.scale_strength(factor)
	else:
		_brush.scale_size(factor)
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not _active or _terrain == null:
		return
	_update_cursor()
	if _stroking:
		if _camera.is_flying():
			_end_stroke()
		elif _hit_valid:
			_history.capture_regions_under(_hit, _brush.size * CAPTURE_MARGIN)
			_driver.stroke_to(_hit, _camera.rotation.y)


func _update_cursor() -> void:
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = _camera.project_ray_origin(mouse)
	var dir: Vector3 = _camera.project_ray_normal(mouse)
	var hit: Vector3 = _terrain.get_intersection(origin, dir, false)
	_hit_valid = (
		is_finite(hit.x) and absf(hit.x) < NO_HIT_THRESHOLD
		and not _camera.is_flying()
	)
	if _hit_valid:
		_hit = hit
	_ring.update_state(_hit, _hit_valid, _brush.size, _tool, _driver.get_brush_texture())


## `erase` (Ctrl held at press) inverts the tint tool only.
func _begin_stroke(erase: bool) -> void:
	_stroking = true
	_history.begin_stroke(TerrainEditorDriver.map_type_for(_tool))
	_history.capture_regions_under(_hit, _brush.size * CAPTURE_MARGIN)
	_driver.begin_stroke(_hit, _camera.rotation.y, erase and _tool == TerrainEditorDriver.Tool.TINT)


func _end_stroke() -> void:
	_stroking = false
	_driver.end_stroke()
	_history.end_stroke()


## Test hook mirroring SculptMode.debug_stroke for the scripted paint test.
func debug_stroke(tool: TerrainEditorDriver.Tool, from_ws: Vector3, to_ws: Vector3,
		frames: int, erase: bool = false) -> void:
	select_tool(tool)
	_hit = from_ws
	_hit_valid = true
	_begin_stroke(erase)
	for i: int in frames:
		await get_tree().process_frame
		_hit = from_ws.lerp(to_ws, float(i + 1) / float(frames))
		_history.capture_regions_under(_hit, _brush.size * CAPTURE_MARGIN)
		_driver.stroke_to(_hit, _camera.rotation.y)
	_end_stroke()
