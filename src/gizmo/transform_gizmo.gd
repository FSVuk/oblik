class_name TransformGizmo
extends Node3D
## Runtime transform gizmo for Layout mode (Alex, 2026-07-25): world-aligned
## move arrows, rotate rings (props), and size handles (water). Space cycles
## the mode set the attached target supports. Godot's editor gizmos are
## editor-only, so this is our own: unshaded, depth-test-off, screen-constant
## scale. It never touches data — it emits deltas; LayoutMode applies them
## through the stores, which own persistence.

signal translated(axis: Vector3, delta: float)
signal rotated(axis: Vector3, delta_angle: float)
signal sized(axis: Vector3, delta: float)
signal drag_ended
signal mode_changed

enum Mode { MOVE, ROTATE, SIZE }

const ARROW_LENGTH: float = 1.0
const RING_RADIUS: float = 0.8
const GRAB_TOLERANCE: float = 0.14
const SCREEN_SCALE: float = 0.13

const AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
const AXIS_COLORS: Array[Color] = [
	Color(0.90, 0.28, 0.28),
	Color(0.38, 0.85, 0.38),
	Color(0.32, 0.55, 0.95),
]

var _mode_cycle: Array = [Mode.MOVE]
var _mode: int = Mode.MOVE
var _move_root: Node3D
var _rotate_root: Node3D
var _size_root: Node3D
var _dragging: bool = false
var _drag_axis: Vector3 = Vector3.RIGHT
var _drag_kind: int = Mode.MOVE
var _drag_last_t: float = 0.0
var _drag_last_vec: Vector3 = Vector3.RIGHT


func _ready() -> void:
	visible = false
	_move_root = Node3D.new()
	_rotate_root = Node3D.new()
	_size_root = Node3D.new()
	add_child(_move_root)
	add_child(_rotate_root)
	add_child(_size_root)
	for i: int in 3:
		_build_arrow(_move_root, AXES[i], AXIS_COLORS[i], false)
		_build_ring(_rotate_root, i)
	_build_arrow(_size_root, Vector3.RIGHT, AXIS_COLORS[0], true)
	_build_arrow(_size_root, Vector3.UP, AXIS_COLORS[1], false)
	_build_arrow(_size_root, Vector3.BACK, AXIS_COLORS[2], true)


func attach(world_pos: Vector3, mode_cycle: Array) -> void:
	_mode_cycle = mode_cycle if not mode_cycle.is_empty() else [Mode.MOVE]
	_mode = _mode_cycle[0]
	global_position = world_pos
	visible = true
	_apply_mode_visibility()


func detach() -> void:
	visible = false
	_dragging = false


func set_world_pos(world_pos: Vector3) -> void:
	global_position = world_pos


func cycle_mode() -> void:
	if _mode_cycle.size() < 2 or _dragging:
		return
	var index: int = _mode_cycle.find(_mode)
	_mode = _mode_cycle[(index + 1) % _mode_cycle.size()]
	_apply_mode_visibility()
	mode_changed.emit()


func mode_name() -> String:
	match _mode:
		Mode.ROTATE:
			return "rotate"
		Mode.SIZE:
			return "size"
		_:
			return "move"


func next_mode_name() -> String:
	if _mode_cycle.size() < 2:
		return ""
	var index: int = _mode_cycle.find(_mode)
	var next: int = _mode_cycle[(index + 1) % _mode_cycle.size()]
	match next:
		Mode.ROTATE:
			return "rotate"
		Mode.SIZE:
			return "size"
		_:
			return "move"


func is_dragging() -> bool:
	return _dragging


## Attempt to grab a handle with a mouse ray. True = the click is ours.
func try_begin_drag(ray_origin: Vector3, ray_dir: Vector3) -> bool:
	if not visible:
		return false
	var s: float = scale.x
	var origin: Vector3 = global_position
	var tolerance: float = GRAB_TOLERANCE * s
	if _mode == Mode.ROTATE:
		var best_axis: int = -1
		var best_err: float = tolerance
		for i: int in 3:
			var hit: Variant = _ray_plane(origin, AXES[i], ray_origin, ray_dir)
			if hit == null:
				continue
			var err: float = absf(((hit as Vector3) - origin).length() - RING_RADIUS * s)
			if err < best_err:
				best_err = err
				best_axis = i
		if best_axis < 0:
			return false
		_drag_axis = AXES[best_axis]
		_drag_kind = Mode.ROTATE
		var grab: Variant = _ray_plane(origin, _drag_axis, ray_origin, ray_dir)
		_drag_last_vec = ((grab as Vector3) - origin).normalized()
		_dragging = true
		return true
	# MOVE / SIZE share the axis-handle grab.
	var axes: Array[Vector3] = AXES.duplicate()
	var best: int = -1
	var best_d: float = tolerance
	for i: int in axes.size():
		var t: float = closest_axis_t(origin, axes[i], ray_origin, ray_dir)
		if t < 0.0 or t > ARROW_LENGTH * s * 1.2:
			continue
		var on_axis: Vector3 = origin + axes[i] * t
		var on_ray: Vector3 = ray_origin + ray_dir * maxf((on_axis - ray_origin).dot(ray_dir), 0.0)
		var d: float = on_axis.distance_to(on_ray)
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return false
	_drag_axis = AXES[best]
	_drag_kind = _mode
	_drag_last_t = closest_axis_t(origin, _drag_axis, ray_origin, ray_dir)
	_dragging = true
	return true


func update_drag(ray_origin: Vector3, ray_dir: Vector3) -> void:
	if not _dragging:
		return
	var origin: Vector3 = global_position
	if _drag_kind == Mode.ROTATE:
		var hit: Variant = _ray_plane(origin, _drag_axis, ray_origin, ray_dir)
		if hit == null:
			return
		var vec: Vector3 = ((hit as Vector3) - origin).normalized()
		var delta: float = atan2(
			_drag_last_vec.cross(vec).dot(_drag_axis), _drag_last_vec.dot(vec))
		if absf(delta) > 0.0001:
			_drag_last_vec = vec
			rotated.emit(_drag_axis, delta)
	else:
		var t: float = closest_axis_t(origin, _drag_axis, ray_origin, ray_dir)
		var delta: float = t - _drag_last_t
		if absf(delta) > 0.0001:
			_drag_last_t = t
			if _drag_kind == Mode.SIZE:
				sized.emit(_drag_axis, delta)
			else:
				translated.emit(_drag_axis, delta)


func end_drag() -> void:
	if _dragging:
		_dragging = false
		drag_ended.emit()


func _process(_delta: float) -> void:
	if not visible:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var s: float
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		s = camera.size * SCREEN_SCALE
	else:
		s = clampf(camera.global_position.distance_to(global_position) * SCREEN_SCALE, 0.5, 400.0)
	scale = Vector3.ONE * s


func _apply_mode_visibility() -> void:
	_move_root.visible = _mode == Mode.MOVE
	_rotate_root.visible = _mode == Mode.ROTATE
	_size_root.visible = _mode == Mode.SIZE


static func closest_axis_t(axis_origin: Vector3, axis_dir: Vector3,
		ray_origin: Vector3, ray_dir: Vector3) -> float:
	var w: Vector3 = ray_origin - axis_origin
	var a_dot_d: float = axis_dir.dot(ray_dir)
	var denom: float = 1.0 - a_dot_d * a_dot_d
	if absf(denom) < 0.0001:
		return 0.0
	return (w.dot(axis_dir) - w.dot(ray_dir) * a_dot_d) / denom


static func _ray_plane(plane_origin: Vector3, normal: Vector3,
		ray_origin: Vector3, ray_dir: Vector3) -> Variant:
	var denom: float = normal.dot(ray_dir)
	if absf(denom) < 0.0001:
		return null
	var t: float = normal.dot(plane_origin - ray_origin) / denom
	if t < 0.0:
		return null
	return ray_origin + ray_dir * t


func _build_arrow(parent: Node3D, axis: Vector3, color: Color, cube_tip: bool) -> void:
	var holder := Node3D.new()
	holder.name = "Axis"
	parent.add_child(holder)
	_orient_to_axis(holder, axis)

	var shaft := MeshInstance3D.new()
	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.015
	shaft_mesh.bottom_radius = 0.015
	shaft_mesh.height = ARROW_LENGTH * 0.8
	shaft.mesh = shaft_mesh
	shaft.position = Vector3(0, ARROW_LENGTH * 0.4, 0)
	shaft.material_override = _handle_material(color)
	holder.add_child(shaft)

	var tip := MeshInstance3D.new()
	if cube_tip:
		var cube := BoxMesh.new()
		cube.size = Vector3.ONE * 0.11
		tip.mesh = cube
	else:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.055
		cone.height = 0.2
		tip.mesh = cone
	tip.position = Vector3(0, ARROW_LENGTH * 0.9, 0)
	tip.material_override = _handle_material(color)
	holder.add_child(tip)


func _build_ring(parent: Node3D, axis_index: int) -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = RING_RADIUS - 0.02
	torus.outer_radius = RING_RADIUS + 0.02
	ring.mesh = torus
	ring.material_override = _handle_material(AXIS_COLORS[axis_index])
	# TorusMesh lies in the XZ plane (around Y). Reorient for X and Z rings.
	match axis_index:
		0:
			ring.rotation_degrees = Vector3(0, 0, 90)
		2:
			ring.rotation_degrees = Vector3(90, 0, 0)
	parent.add_child(ring)


func _orient_to_axis(node: Node3D, axis: Vector3) -> void:
	# Handles are built along +Y; rotate the holder onto the target axis.
	if axis == Vector3.RIGHT:
		node.rotation_degrees = Vector3(0, 0, -90)
	elif axis == Vector3.BACK:
		node.rotation_degrees = Vector3(90, 0, 0)


static func _handle_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.no_depth_test = true
	mat.render_priority = 10
	return mat
