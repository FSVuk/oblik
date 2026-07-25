class_name WaterStore
extends Node
## Water volumes (approved 2026-07-25): flat translucent rectangles for
## visualizing lakes. water.json sidecar in the world dir, same resilience
## contract as props.json — missing/malformed warns and never blocks load,
## written immediately on change. Visualization only: not in the §7.3 export
## bundle (extending world_manifest with these rects is an M4 conversation).

signal store_warning(message: String)
signal water_changed

const FILE_NAME: String = "water.json"
const DEFAULT_SIZE: float = 64.0
const DEFAULT_COLOR := Color("3a6b7a")
const DEFAULT_OPACITY: float = 0.55

## Called before the actual disk write (session backup rotation, M5).
var backup_hook: Callable = Callable()

var _world_dir: String = ""
var _parent: Node3D = null
var _volumes: Array[Dictionary] = []  # {center: Vector2, size: Vector2, surface_y, color, opacity, node}
var _selected: int = -1


func load_water(world_dir: String, parent: Node3D) -> void:
	if _parent != null and not _volumes.is_empty():
		unload()
	_world_dir = world_dir
	_parent = parent
	_volumes.clear()
	var path: String = world_dir.path_join(FILE_NAME)
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or not (parsed.get("volumes") is Array):
		store_warning.emit("water.json malformed — continuing with no water volumes")
		return
	for entry: Variant in (parsed["volumes"] as Array):
		if not entry is Dictionary:
			continue
		var center_arr: Variant = entry.get("center", [])
		var size_arr: Variant = entry.get("size", [])
		if not (center_arr is Array) or (center_arr as Array).size() != 2 \
				or not (size_arr is Array) or (size_arr as Array).size() != 2:
			store_warning.emit("water.json: bad volume entry skipped")
			continue
		_spawn({
			"center": Vector2(center_arr[0], center_arr[1]),
			"size": Vector2(maxf(size_arr[0], 1.0), maxf(size_arr[1], 1.0)),
			"surface_y": float(entry.get("surface_y", 0.0)),
			"color": Color.from_string(str(entry.get("color", "")), DEFAULT_COLOR),
			"opacity": clampf(float(entry.get("opacity", DEFAULT_OPACITY)), 0.05, 1.0),
		})
	water_changed.emit()


## World switch (M5): free spawned nodes deterministically and clear state.
func unload() -> void:
	select(-1)
	for v: Dictionary in _volumes:
		(v["node"] as Node3D).free()
	_volumes.clear()
	_selected = -1
	water_changed.emit()


func count() -> int:
	return _volumes.size()


func get_volume(index: int) -> Dictionary:
	if index < 0 or index >= _volumes.size():
		return {}
	return _volumes[index]


func selected_index() -> int:
	return _selected


func add_volume(center: Vector2, surface_y: float) -> int:
	_spawn({
		"center": center,
		"size": Vector2(DEFAULT_SIZE, DEFAULT_SIZE),
		"surface_y": surface_y,
		"color": DEFAULT_COLOR,
		"opacity": DEFAULT_OPACITY,
	})
	save()
	water_changed.emit()
	return _volumes.size() - 1


func remove_volume(index: int) -> void:
	if index < 0 or index >= _volumes.size():
		return
	(_volumes[index]["node"] as Node3D).queue_free()
	_volumes.remove_at(index)
	if _selected == index:
		_selected = -1
	elif _selected > index:
		_selected -= 1
	save()
	water_changed.emit()


func set_size(index: int, size: Vector2, persist: bool = true) -> void:
	if index < 0 or index >= _volumes.size():
		return
	size = size.clamp(Vector2.ONE, Vector2(4096, 4096))
	_volumes[index]["size"] = size
	_rebuild_mesh(_volumes[index])
	if persist:
		save()


func set_surface_y(index: int, surface_y: float, persist: bool = true) -> void:
	if index < 0 or index >= _volumes.size():
		return
	_volumes[index]["surface_y"] = surface_y
	var center: Vector2 = _volumes[index]["center"]
	(_volumes[index]["node"] as Node3D).position = Vector3(center.x, surface_y, center.y)
	if persist:
		save()


func set_center(index: int, center: Vector2, persist: bool = true) -> void:
	if index < 0 or index >= _volumes.size():
		return
	_volumes[index]["center"] = center
	(_volumes[index]["node"] as Node3D).position = Vector3(
		center.x, _volumes[index]["surface_y"], center.y)
	if persist:
		save()


## Ray hit against the volume's surface rectangle, for click picking.
func pick(index: int, ray_origin: Vector3, ray_dir: Vector3) -> bool:
	var v: Dictionary = get_volume(index)
	if v.is_empty() or absf(ray_dir.y) < 0.0001:
		return false
	var t: float = (float(v["surface_y"]) - ray_origin.y) / ray_dir.y
	if t < 0.0:
		return false
	var p: Vector3 = ray_origin + ray_dir * t
	var c: Vector2 = v["center"]
	var half: Vector2 = (v["size"] as Vector2) * 0.5
	return absf(p.x - c.x) <= half.x and absf(p.z - c.y) <= half.y


func select(index: int) -> void:
	if _selected >= 0 and _selected < _volumes.size():
		_apply_material(_volumes[_selected], false)
	_selected = index if index >= 0 and index < _volumes.size() else -1
	if _selected >= 0:
		_apply_material(_volumes[_selected], true)


func nearest_index(to: Vector3) -> int:
	var best: int = -1
	var best_d: float = INF
	for i: int in _volumes.size():
		var c: Vector2 = _volumes[i]["center"]
		var d: float = Vector2(c.x - to.x, c.y - to.z).length()
		if d < best_d:
			best_d = d
			best = i
	return best


## The sim-contract view of the volumes (world_manifest.json "water", M4):
## analytic rects only — color/opacity stay editor-side.
func to_manifest_array() -> Array:
	var out: Array = []
	for v: Dictionary in _volumes:
		out.append({
			"center": [(v["center"] as Vector2).x, (v["center"] as Vector2).y],
			"size": [(v["size"] as Vector2).x, (v["size"] as Vector2).y],
			"surface_y": v["surface_y"],
		})
	return out


func save() -> void:
	if backup_hook.is_valid():
		backup_hook.call()
	var out: Array = []
	for v: Dictionary in _volumes:
		out.append({
			"center": [v["center"].x, v["center"].y],
			"size": [v["size"].x, v["size"].y],
			"surface_y": v["surface_y"],
			"color": (v["color"] as Color).to_html(false),
			"opacity": v["opacity"],
		})
	var file := FileAccess.open(_world_dir.path_join(FILE_NAME), FileAccess.WRITE)
	if file == null:
		store_warning.emit("cannot write water.json (error %d)" % FileAccess.get_open_error())
		return
	file.store_string(JSON.stringify({"version": 1, "volumes": out}, "  "))
	file.close()


func _spawn(volume: Dictionary) -> void:
	var node := MeshInstance3D.new()
	node.name = "WaterVolume"
	volume["node"] = node
	_parent.add_child(node)
	_volumes.append(volume)
	_rebuild_mesh(volume)
	_apply_material(volume, false)


func _rebuild_mesh(volume: Dictionary) -> void:
	var mesh := PlaneMesh.new()
	mesh.size = volume["size"]
	var node: MeshInstance3D = volume["node"]
	node.mesh = mesh
	var center: Vector2 = volume["center"]
	node.position = Vector3(center.x, volume["surface_y"], center.y)


func _apply_material(volume: Dictionary, highlighted: bool) -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var color: Color = volume["color"]
	color.a = volume["opacity"]
	if highlighted:
		color = color.lightened(0.35)
		color.a = minf(color.a + 0.2, 1.0)
	mat.albedo_color = color
	mat.roughness = 0.15
	(volume["node"] as MeshInstance3D).material_override = mat
