class_name SculptMode
extends Node
## Sculpt mode (CLAUDE.md §9 M1): tool hotkeys, LMB strokes, cursor raycast.
## Routes everything through the brush/driver layer — no Terrain3D calls from
## UI, no UI knowledge in the brush (§10). Active only when main's mode
## coordinator says so (Tab toggles Sculpt ↔ Material, §9 M2).
##
## Frozen-track bindings (freeze at end of M2), kept OFF the WASD flight
## cluster per Alex (2026-07-25) and fully inert while RMB-flying:
## H raise, J lower, K smooth, L flatten-to-sampled, M mountains; [ ] size,
## Shift+[ ] strength; wheel when not flying = size (Shift: strength).
## Undo/redo/save chords are global and live in main.gd.

signal tool_changed(tool: TerrainEditorDriver.Tool)
signal void_clicked

const SIZE_STEP: float = 1.12
const STRENGTH_STEP: float = 1.12
const NO_HIT_THRESHOLD: float = 3.0e38
## Brush dabs can bleed slightly past the nominal radius.
const CAPTURE_MARGIN: float = 1.3

var _terrain: Terrain3D = null
var _camera: FlyCamera = null
var _brush: BrushState = null
var _driver: TerrainEditorDriver = null
var _history: StrokeHistory = null
var _ring: CursorRing = null

var _active: bool = true
var _hit: Vector3 = Vector3.ZERO
var _hit_valid: bool = false
var _stroking: bool = false
var _tool: TerrainEditorDriver.Tool = TerrainEditorDriver.Tool.RAISE


func setup(terrain: Terrain3D, camera: FlyCamera, brush: BrushState,
		driver: TerrainEditorDriver, history: StrokeHistory, ring: CursorRing) -> void:
	_terrain = terrain
	_camera = camera
	_brush = brush
	_driver = driver
	_history = history
	_ring = ring


## World switch (M5): reassign the terrain ref ONLY — setup() connects signals
## exactly once at boot and must never run twice.
func retarget(terrain: Terrain3D) -> void:
	if _stroking:
		_end_stroke()
	_terrain = terrain


## Mode activation: takes over the driver with this mode's brush and tool.
func set_active(active: bool) -> void:
	if _active == active:
		return
	if _stroking:
		_end_stroke()
	_active = active
	if _active:
		_driver.set_brush(_brush)
		_driver.set_tool(_tool)


func get_brush() -> BrushState:
	return _brush


func get_tool() -> TerrainEditorDriver.Tool:
	return _tool


func select_tool(tool: TerrainEditorDriver.Tool) -> void:
	if _stroking:
		_end_stroke()
	_tool = tool
	if _active:
		_driver.set_tool(tool)
	tool_changed.emit(tool)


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
	# The keyboard belongs to the fly camera while RMB is held.
	if _camera.is_flying():
		return
	if key.echo:
		if key.physical_keycode == KEY_BRACKETLEFT or key.physical_keycode == KEY_BRACKETRIGHT:
			_handle_bracket(key)
		return
	match key.physical_keycode:
		KEY_H:
			select_tool(TerrainEditorDriver.Tool.RAISE)
		KEY_J:
			select_tool(TerrainEditorDriver.Tool.LOWER)
		KEY_K:
			select_tool(TerrainEditorDriver.Tool.SMOOTH)
		KEY_L:
			select_tool(TerrainEditorDriver.Tool.FLATTEN)
		KEY_M:
			select_tool(TerrainEditorDriver.Tool.MOUNTAIN)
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
					_begin_stroke()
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


func _begin_stroke() -> void:
	_stroking = true
	_history.begin_stroke(TerrainEditorDriver.map_type_for(_tool))
	# Snapshot before the first operate touches the maps (§8).
	_history.capture_regions_under(_hit, _brush.size * CAPTURE_MARGIN)
	_driver.begin_stroke(_hit, _camera.rotation.y)


func _end_stroke() -> void:
	_stroking = false
	_driver.end_stroke()
	_history.end_stroke()


## Test hook: drives the exact begin/tick/end code path with synthetic cursor
## positions. Used by the scripted stroke test (`stroketest=` arg).
func debug_stroke(tool: TerrainEditorDriver.Tool, from_ws: Vector3, to_ws: Vector3,
		frames: int) -> void:
	select_tool(tool)
	_hit = from_ws
	_hit_valid = true
	_begin_stroke()
	for i: int in frames:
		await get_tree().process_frame
		_hit = from_ws.lerp(to_ws, float(i + 1) / float(frames))
		_history.capture_regions_under(_hit, _brush.size * CAPTURE_MARGIN)
		_driver.stroke_to(_hit, _camera.rotation.y)
	_end_stroke()
