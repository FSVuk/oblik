class_name SculptMode
extends Node
## Sculpt mode (CLAUDE.md §9 M1): tool hotkeys Q/W/E/R/T, LMB strokes, cursor
## raycast, undo/save chords. Routes everything through the brush/driver layer —
## no Terrain3D calls from UI, no UI knowledge in the brush (§10).
##
## Provisional bindings (freeze at end of M2), kept OFF the WASD flight cluster
## per Alex's request (2026-07-25) and fully inert while RMB-flying:
## H raise, J lower, K smooth, L flatten-to-sampled, M mountains; [ ] size,
## Shift+[ ] strength; wheel when not flying = size (Shift: strength);
## Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y undo/redo; Ctrl+S save.

signal tool_changed(tool: TerrainEditorDriver.SculptTool)
signal save_requested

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

var _hit: Vector3 = Vector3.ZERO
var _hit_valid: bool = false
var _stroking: bool = false


func setup(terrain: Terrain3D, camera: FlyCamera, brush: BrushState,
		driver: TerrainEditorDriver, history: StrokeHistory, ring: CursorRing) -> void:
	_terrain = terrain
	_camera = camera
	_brush = brush
	_driver = driver
	_history = history
	_ring = ring


func select_tool(tool: TerrainEditorDriver.SculptTool) -> void:
	if _stroking:
		_end_stroke()
	_driver.set_tool(tool)
	tool_changed.emit(tool)


func _unhandled_input(event: InputEvent) -> void:
	if _terrain == null:
		return
	if event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event)


func _handle_key(key: InputEventKey) -> void:
	if not key.pressed:
		return
	# The keyboard belongs to the fly camera while RMB is held — no sculpt
	# hotkey may fire mid-flight (Alex kept tool-switching with the fly keys).
	if _camera.is_flying():
		return
	if key.echo:
		# Only the size/strength steppers repeat.
		if key.physical_keycode == KEY_BRACKETLEFT or key.physical_keycode == KEY_BRACKETRIGHT:
			_handle_bracket(key)
		return
	if key.ctrl_pressed:
		match key.physical_keycode:
			KEY_Z:
				if key.shift_pressed:
					_history.redo()
				else:
					_history.undo()
				get_viewport().set_input_as_handled()
			KEY_Y:
				_history.redo()
				get_viewport().set_input_as_handled()
			KEY_S:
				save_requested.emit()
				get_viewport().set_input_as_handled()
		return
	match key.physical_keycode:
		KEY_H:
			select_tool(TerrainEditorDriver.SculptTool.RAISE)
		KEY_J:
			select_tool(TerrainEditorDriver.SculptTool.LOWER)
		KEY_K:
			select_tool(TerrainEditorDriver.SculptTool.SMOOTH)
		KEY_L:
			select_tool(TerrainEditorDriver.SculptTool.FLATTEN)
		KEY_M:
			select_tool(TerrainEditorDriver.SculptTool.MOUNTAIN)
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
	# W is both a tool key and a fly key; flying always wins while RMB is held —
	# sculpting is disabled for the duration and any live stroke ends.
	if _camera.is_flying():
		if _stroking:
			_end_stroke()
		return
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if mb.pressed and _hit_valid:
				_begin_stroke()
			elif not mb.pressed and _stroking:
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
	if _terrain == null:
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
	_ring.update_state(_hit, _hit_valid, _brush.size, _driver.get_tool(),
		_driver.get_brush_texture())


func _begin_stroke() -> void:
	_stroking = true
	_history.begin_stroke()
	# Snapshot before the first operate touches the maps (§8).
	_history.capture_regions_under(_hit, _brush.size * CAPTURE_MARGIN)
	_driver.begin_stroke(_hit, _camera.rotation.y)


func _end_stroke() -> void:
	_stroking = false
	_driver.end_stroke()
	_history.end_stroke()


## Test hook: drives the exact begin/tick/end code path with synthetic cursor
## positions. Used by the scripted stroke test (`stroketest=` arg).
func debug_stroke(tool: TerrainEditorDriver.SculptTool, from_ws: Vector3, to_ws: Vector3,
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
