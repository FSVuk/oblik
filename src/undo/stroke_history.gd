class_name StrokeHistory
extends RefCounted
## Snapshot-based undo (CLAUDE.md §8). One entry per stroke: a copy of the
## Image of the ONE map type that stroke edits (sculpt → height, paint/spray →
## control, tint → color) for every region the brush touched, with the snapshot
## set extended live as a stroke crosses region borders. Redo entries are
## inverse snapshots captured at undo time. Terrain maps only — props stay
## outside this system by design (§7.5 fence).

signal depth_changed(undo_count: int, redo_count: int, cap: int)
signal terrain_modified

var _terrain: Terrain3D = null
var _cap: int = 32
var _undo_stack: Array[Dictionary] = []  # {type: MapType, maps: {Vector2i: Image}}
var _redo_stack: Array[Dictionary] = []
var _current_maps: Dictionary = {}
var _current_type: int = Terrain3DRegion.TYPE_HEIGHT
var _stroking: bool = false


func setup(terrain: Terrain3D, cap: int) -> void:
	_terrain = terrain
	_cap = maxi(cap, 1)


## World switch (M5): drop all snapshots — they hold the old world's Images.
func reset(terrain: Terrain3D) -> void:
	_terrain = terrain
	_undo_stack.clear()
	_redo_stack.clear()
	_current_maps = {}
	_stroking = false
	_emit_depth()


func undo_count() -> int:
	return _undo_stack.size()


func begin_stroke(map_type: int) -> void:
	_stroking = true
	_current_type = map_type
	_current_maps = {}


## Called before/during the stroke for the brush's current footprint —
## snapshots each region the first time the stroke reaches it (§8).
func capture_regions_under(center: Vector3, radius: float) -> void:
	if not _stroking:
		return
	for loc: Vector2i in _regions_overlapping(center, radius):
		if _current_maps.has(loc):
			continue
		if not _terrain.data.has_region(loc):
			continue
		var region: Terrain3DRegion = _terrain.data.get_region(loc)
		_current_maps[loc] = region.get_map(_current_type).duplicate()


func end_stroke() -> void:
	_stroking = false
	if _current_maps.is_empty():
		return
	_undo_stack.push_back({"type": _current_type, "maps": _current_maps})
	_current_maps = {}
	while _undo_stack.size() > _cap:
		_undo_stack.pop_front()
	_redo_stack.clear()
	_emit_depth()
	terrain_modified.emit()


func undo() -> bool:
	if _undo_stack.is_empty() or _stroking:
		return false
	var entry: Dictionary = _undo_stack.pop_back()
	_redo_stack.push_back(_capture_current_of(entry))
	_restore(entry)
	_emit_depth()
	terrain_modified.emit()
	return true


func redo() -> bool:
	if _redo_stack.is_empty() or _stroking:
		return false
	var entry: Dictionary = _redo_stack.pop_back()
	_undo_stack.push_back(_capture_current_of(entry))
	_restore(entry)
	_emit_depth()
	terrain_modified.emit()
	return true


func _capture_current_of(entry: Dictionary) -> Dictionary:
	var map_type: int = entry["type"]
	var snapshot: Dictionary = {}
	for loc: Vector2i in (entry["maps"] as Dictionary).keys():
		if _terrain.data.has_region(loc):
			snapshot[loc] = _terrain.data.get_region(loc).get_map(map_type).duplicate()
	return {"type": map_type, "maps": snapshot}


func _restore(entry: Dictionary) -> void:
	var map_type: int = entry["type"]
	var maps: Dictionary = entry["maps"]
	for loc: Vector2i in maps.keys():
		if not _terrain.data.has_region(loc):
			continue
		var region: Terrain3DRegion = _terrain.data.get_region(loc)
		# duplicate() again: the region will keep editing the assigned Image
		# in place, and the history copy must stay pristine for redo cycles.
		region.set_map(map_type, (maps[loc] as Image).duplicate())
		region.modified = true
	_terrain.data.update_maps(map_type, true, false)


func _regions_overlapping(center: Vector3, radius: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var span: float = float(_terrain.region_size) * _terrain.vertex_spacing
	var min_loc := Vector2i(
		floori((center.x - radius) / span),
		floori((center.z - radius) / span))
	var max_loc := Vector2i(
		floori((center.x + radius) / span),
		floori((center.z + radius) / span))
	for ry: int in range(min_loc.y, max_loc.y + 1):
		for rx: int in range(min_loc.x, max_loc.x + 1):
			out.append(Vector2i(rx, ry))
	return out


func _emit_depth() -> void:
	depth_changed.emit(_undo_stack.size(), _redo_stack.size(), _cap)
