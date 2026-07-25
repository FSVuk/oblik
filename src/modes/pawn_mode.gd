class_name PawnMode
extends Node
## Pawn mode (M5): the Kenshi-style vantage — click ground to spawn or order
## walkers, wheel dollies the camera, optional follow-cam. Bar button only
## (no new hotkey); Del/Esc/LMB mirror the frozen Layout semantics.

signal tool_changed(tool: int)
signal selection_changed
signal status_changed(text: String)
signal void_clicked

enum Tool { SPAWN, SELECT }

const NO_HIT_THRESHOLD: float = 3.0e38
const RING_COLOR := Color(0.95, 0.85, 0.6)
const STATUS_REFRESH: float = 0.25

var _terrain: Terrain3D = null
var _camera: FlyCamera = null
var _ring: CursorRing = null
var _pawns: PawnManager = null

var _active: bool = false
var _tool: int = Tool.SPAWN
var _hit: Vector3 = Vector3.ZERO
var _hit_valid: bool = false
var _run_default: bool = false
var _follow: bool = false
var _follow_offset: Vector3 = Vector3.ZERO
var _was_flying: bool = false
var _status_accum: float = 0.0


func setup(terrain: Terrain3D, camera: FlyCamera, ring: CursorRing,
		pawns: PawnManager) -> void:
	_terrain = terrain
	_camera = camera
	_ring = ring
	_pawns = pawns


## World switch: reassign the terrain ref only (setup connects nothing today,
## but the rule is uniform across modes).
func retarget(terrain: Terrain3D) -> void:
	_terrain = terrain


func set_active(active: bool) -> void:
	if _active == active:
		return
	_active = active
	if not _active:
		_pawns.select(-1)
		selection_changed.emit()


func get_tool() -> int:
	return _tool


func select_tool(tool: int) -> void:
	_tool = tool
	tool_changed.emit(tool)


func set_run_default(on: bool) -> void:
	_run_default = on


func set_follow(on: bool) -> void:
	_follow = on
	_capture_follow_offset()


func clear_all() -> void:
	_pawns.clear_all()
	selection_changed.emit()


## Camera teleports (bookmarks, minimap jumps) must not yank a followed pawn.
func notify_camera_teleport() -> void:
	_capture_follow_offset()


func _capture_follow_offset() -> void:
	if _pawns.selected_index() >= 0:
		_follow_offset = _camera.global_position \
			- _pawns.get_pawn_position(_pawns.selected_index())


func _unhandled_input(event: InputEvent) -> void:
	if not _active or _terrain == null:
		return
	if event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event)


func _handle_key(key: InputEventKey) -> void:
	if not key.pressed or key.echo or key.ctrl_pressed:
		return
	if _camera.is_flying():
		return
	match key.physical_keycode:
		KEY_DELETE:
			if _pawns.selected_index() >= 0:
				_pawns.remove(_pawns.selected_index())
				selection_changed.emit()
			get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			_pawns.select(-1)
			selection_changed.emit()
			get_viewport().set_input_as_handled()


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if _camera.is_flying():
		return
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_handle_click(mb)
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				_camera.dolly(3.0, mb.shift_pressed)
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				_camera.dolly(-3.0, mb.shift_pressed)
				get_viewport().set_input_as_handled()


func _handle_click(mb: InputEventMouseButton) -> void:
	var ray_o: Vector3 = _camera.project_ray_origin(mb.position)
	var ray_d: Vector3 = _camera.project_ray_normal(mb.position)
	# Clicking a pawn always selects it, whatever the tool.
	var best: int = -1
	var best_t: float = INF
	for i: int in _pawns.count():
		var hit: Variant = _pawns.pawn_aabb(i).intersects_ray(ray_o, ray_d)
		if hit != null:
			var t: float = ((hit as Vector3) - ray_o).length()
			if t < best_t:
				best_t = t
				best = i
	if best >= 0:
		_pawns.select(best)
		_capture_follow_offset()
		selection_changed.emit()
		return
	if not _hit_valid:
		void_clicked.emit()
		return
	if _tool == Tool.SPAWN:
		var index: int = _pawns.spawn(_hit)
		_pawns.select(index)
		_capture_follow_offset()
		selection_changed.emit()
	elif _pawns.selected_index() >= 0:
		_pawns.order_move(_pawns.selected_index(), _hit,
			_run_default or mb.shift_pressed)


func _process(delta: float) -> void:
	if not _active or _terrain == null:
		return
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
	_ring.update_simple(_hit, _hit_valid, 2.0, RING_COLOR)

	# Follow-cam: glue the camera's offset to the selected pawn, except while
	# the user is actively flying (their hand wins; recapture on release).
	if _camera.is_flying():
		_was_flying = true
	elif _was_flying:
		_was_flying = false
		_capture_follow_offset()
	elif _follow and _pawns.selected_index() >= 0:
		_camera.global_position = \
			_pawns.get_pawn_position(_pawns.selected_index()) + _follow_offset

	_status_accum += delta
	if _status_accum >= STATUS_REFRESH:
		_status_accum = 0.0
		status_changed.emit(_pawns.status_line())


## Test hooks.
func debug_spawn(at: Vector3) -> int:
	var index: int = _pawns.spawn(at)
	_pawns.select(index)
	_capture_follow_offset()
	return index


func debug_order(index: int, to: Vector3, run: bool) -> void:
	_pawns.order_move(index, to, run)
