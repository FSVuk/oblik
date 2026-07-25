class_name PropsStore
extends Node
## Scale-reference dummies persistence (CLAUDE.md §7.5): props.json sidecar in
## the world dir, written immediately on every change. A missing or malformed
## file warns in a toast and never blocks world load. Deliberately OUTSIDE the
## terrain undo system and the export bundle (the fence).

signal store_warning(message: String)
signal props_changed

const FILE_NAME: String = "props.json"

## Called before the actual disk write (session backup rotation, M5).
var backup_hook: Callable = Callable()

var _world_dir: String = ""
var _parent: Node3D = null
var _props: Array[Dictionary] = []  # {shape, position: Vector3, rotation: Vector3, scale, node}
var _selected: int = -1


func load_props(world_dir: String, parent: Node3D) -> void:
	if _parent != null and not _props.is_empty():
		unload()
	_world_dir = world_dir
	_parent = parent
	_props.clear()
	var path: String = world_dir.path_join(FILE_NAME)
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or not (parsed.get("props") is Array):
		store_warning.emit("props.json malformed — continuing with no props (§7.5)")
		return
	for entry: Variant in (parsed["props"] as Array):
		if not entry is Dictionary:
			continue
		var shape: String = str(entry.get("shape", ""))
		if not PropShapes.SHAPES.has(shape):
			store_warning.emit("props.json: unknown shape '%s' skipped" % shape)
			continue
		var pos_arr: Variant = entry.get("position", [])
		if not (pos_arr is Array) or (pos_arr as Array).size() != 3:
			store_warning.emit("props.json: bad position for a '%s' skipped" % shape)
			continue
		# Full euler rotation (gizmo era); legacy rotation_y-only files migrate.
		var rot := Vector3(0.0, float(entry.get("rotation_y", 0.0)), 0.0)
		var rot_arr: Variant = entry.get("rotation", null)
		if rot_arr is Array and (rot_arr as Array).size() == 3:
			rot = Vector3(rot_arr[0], rot_arr[1], rot_arr[2])
		_spawn({
			"shape": shape,
			"position": Vector3(pos_arr[0], pos_arr[1], pos_arr[2]),
			"rotation": rot,
			"scale": maxf(float(entry.get("scale", 1.0)), 0.05),
		})
	props_changed.emit()


## World switch (M5): free spawned nodes deterministically and clear state.
func unload() -> void:
	select(-1)
	for p: Dictionary in _props:
		(p["node"] as Node3D).free()
	_props.clear()
	_selected = -1
	props_changed.emit()


func count() -> int:
	return _props.size()


func get_prop(index: int) -> Dictionary:
	if index < 0 or index >= _props.size():
		return {}
	return _props[index]


func selected_index() -> int:
	return _selected


func add_prop(shape: String, position: Vector3, rotation_y: float, scale: float) -> int:
	_spawn({
		"shape": shape,
		"position": position,
		"rotation": Vector3(0.0, rotation_y, 0.0),
		"scale": maxf(scale, 0.05),
	})
	save()
	props_changed.emit()
	return _props.size() - 1


func remove_prop(index: int) -> void:
	if index < 0 or index >= _props.size():
		return
	(_props[index]["node"] as Node3D).queue_free()
	_props.remove_at(index)
	if _selected == index:
		_selected = -1
	elif _selected > index:
		_selected -= 1
	save()
	props_changed.emit()


## Rotate around a world-space axis (gizmo rings and the [ ]-rotate keys).
func rotate_world(index: int, axis: Vector3, delta: float, persist: bool = true) -> void:
	if index < 0 or index >= _props.size():
		return
	var node: Node3D = _props[index]["node"]
	node.global_rotate(axis.normalized(), delta)
	_props[index]["rotation"] = node.rotation
	if persist:
		save()


func set_position(index: int, position: Vector3, persist: bool = true) -> void:
	if index < 0 or index >= _props.size():
		return
	_props[index]["position"] = position
	(_props[index]["node"] as Node3D).position = position
	if persist:
		save()


func set_scale(index: int, scale: float, persist: bool = true) -> void:
	if index < 0 or index >= _props.size():
		return
	scale = clampf(scale, 0.25, 4.0)
	_props[index]["scale"] = scale
	(_props[index]["node"] as Node3D).scale = Vector3.ONE * scale
	if persist:
		save()


## Combined world-space AABB of a prop's meshes, for click picking.
func prop_aabb(index: int) -> AABB:
	var node: Node3D = _props[index]["node"]
	var combined := AABB()
	var first: bool = true
	for child: Node in node.get_children():
		if child is MeshInstance3D:
			var mi: MeshInstance3D = child
			var world_aabb: AABB = mi.global_transform * mi.get_aabb()
			combined = world_aabb if first else combined.merge(world_aabb)
			first = false
	return combined


func select(index: int) -> void:
	if _selected >= 0 and _selected < _props.size():
		PropShapes.set_highlighted(_props[_selected]["node"], false)
	_selected = index if index >= 0 and index < _props.size() else -1
	if _selected >= 0:
		PropShapes.set_highlighted(_props[_selected]["node"], true)


## Nearest prop to a world position by horizontal (XZ) distance.
func nearest_index(to: Vector3) -> int:
	var best: int = -1
	var best_d: float = INF
	for i: int in _props.size():
		var p: Vector3 = _props[i]["position"]
		var d: float = Vector2(p.x - to.x, p.z - to.z).length()
		if d < best_d:
			best_d = d
			best = i
	return best


func save() -> void:
	if backup_hook.is_valid():
		backup_hook.call()
	var out: Array = []
	for p: Dictionary in _props:
		var pos: Vector3 = p["position"]
		var rot: Vector3 = p["rotation"]
		out.append({
			"shape": p["shape"],
			"position": [pos.x, pos.y, pos.z],
			"rotation": [rot.x, rot.y, rot.z],
			"scale": p["scale"],
		})
	var file := FileAccess.open(_world_dir.path_join(FILE_NAME), FileAccess.WRITE)
	if file == null:
		store_warning.emit("cannot write props.json (error %d)" % FileAccess.get_open_error())
		return
	file.store_string(JSON.stringify({"version": 1, "props": out}, "  "))
	file.close()


func _spawn(prop: Dictionary) -> void:
	var node: Node3D = PropShapes.build(prop["shape"])
	node.position = prop["position"]
	node.rotation = prop["rotation"]
	node.scale = Vector3.ONE * float(prop["scale"])
	_parent.add_child(node)
	prop["node"] = node
	_props.append(prop)
