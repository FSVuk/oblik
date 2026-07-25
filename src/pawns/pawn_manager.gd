class_name PawnManager
extends Node
## Walking scale probes (M5, Alex-requested): transient 1.8 m figures that
## stride across the terrain so world scale can be FELT. Deliberately not
## gameplay: no persistence, no export, no undo, no AI beyond a straight-line
## ground-following walk. Reuses the §7.5 dummy_person mesh read-only.
## Pawns keep walking in every mode — order a march, Tab away, watch it go.

signal pawns_changed

const WALK_SPEED: float = 1.5
const RUN_SPEED: float = 6.0
const ARRIVE_EPSILON: float = 0.2

var _terrain: Terrain3D = null
var _parent: Node3D = null
var _pawns: Array[Dictionary] = []  # {node, target: Variant, run: bool}
var _selected: int = -1


func setup(terrain: Terrain3D, parent: Node3D) -> void:
	_terrain = terrain
	_parent = parent


## World switch: pawns are cleared by the switch; just re-point the terrain.
func retarget(terrain: Terrain3D) -> void:
	_terrain = terrain


func count() -> int:
	return _pawns.size()


func selected_index() -> int:
	return _selected


func get_pawn_position(index: int) -> Vector3:
	if index < 0 or index >= _pawns.size():
		return Vector3.ZERO
	return (_pawns[index]["node"] as Node3D).global_position


func spawn(at: Vector3) -> int:
	var node: Node3D = PropShapes.build("dummy_person")
	var pos := at
	pos.y = _ground_y(at, at.y)
	node.position = pos
	_parent.add_child(node)
	_pawns.append({"node": node, "target": null, "run": false})
	pawns_changed.emit()
	return _pawns.size() - 1


func order_move(index: int, to: Vector3, run: bool) -> void:
	if index < 0 or index >= _pawns.size():
		return
	_pawns[index]["target"] = to
	_pawns[index]["run"] = run
	# Face the destination (yaw only).
	var node: Node3D = _pawns[index]["node"]
	var flat := Vector3(to.x, node.position.y, to.z)
	if flat.distance_to(node.position) > 0.01:
		node.look_at(flat, Vector3.UP)


func is_moving(index: int) -> bool:
	return index >= 0 and index < _pawns.size() and _pawns[index]["target"] != null


func remove(index: int) -> void:
	if index < 0 or index >= _pawns.size():
		return
	(_pawns[index]["node"] as Node3D).free()
	_pawns.remove_at(index)
	if _selected == index:
		_selected = -1
	elif _selected > index:
		_selected -= 1
	pawns_changed.emit()


func clear_all() -> void:
	for p: Dictionary in _pawns:
		(p["node"] as Node3D).free()
	_pawns.clear()
	_selected = -1
	pawns_changed.emit()


func select(index: int) -> void:
	if _selected >= 0 and _selected < _pawns.size():
		PropShapes.set_highlighted(_pawns[_selected]["node"], false)
	_selected = index if index >= 0 and index < _pawns.size() else -1
	if _selected >= 0:
		PropShapes.set_highlighted(_pawns[_selected]["node"], true)


## Combined world AABB for click picking (same merge as props).
func pawn_aabb(index: int) -> AABB:
	var node: Node3D = _pawns[index]["node"]
	var combined := AABB()
	var first: bool = true
	for child: Node in node.get_children():
		if child is MeshInstance3D:
			var mi: MeshInstance3D = child
			var world_aabb: AABB = mi.global_transform * mi.get_aabb()
			combined = world_aabb if first else combined.merge(world_aabb)
			first = false
	return combined


func status_line() -> String:
	if _pawns.is_empty():
		return "no pawns — Spawn tool + LMB drops a 1.8 m walker"
	var text: String = "pawns %d" % _pawns.size()
	if _selected >= 0:
		var p: Dictionary = _pawns[_selected]
		if p["target"] != null:
			text += " · #%d %s %.1f m/s" % [
				_selected, "running" if p["run"] else "walking",
				RUN_SPEED if p["run"] else WALK_SPEED]
			var to: Vector3 = p["target"]
			var d: float = Vector2(to.x, to.z).distance_to(
				Vector2(get_pawn_position(_selected).x, get_pawn_position(_selected).z))
			text += " · %.0f m to go" % d
		else:
			text += " · #%d idle" % _selected
	return text


func _process(delta: float) -> void:
	if _terrain == null or _pawns.is_empty():
		return
	for p: Dictionary in _pawns:
		if p["target"] == null:
			continue
		var node: Node3D = p["node"]
		var to: Vector3 = p["target"]
		var speed: float = RUN_SPEED if p["run"] else WALK_SPEED
		var flat_delta := Vector2(to.x - node.position.x, to.z - node.position.z)
		var step: float = speed * delta
		if flat_delta.length() <= maxf(step, ARRIVE_EPSILON):
			node.position = Vector3(to.x, _ground_y(to, node.position.y), to.z)
			p["target"] = null
			continue
		var dir: Vector2 = flat_delta.normalized()
		var next := Vector3(
			node.position.x + dir.x * step, node.position.y,
			node.position.z + dir.y * step)
		next.y = _ground_y(next, node.position.y)
		node.position = next


func _ground_y(at: Vector3, fallback: float) -> float:
	var h: float = _terrain.data.get_height(at)
	return fallback if is_nan(h) else h
