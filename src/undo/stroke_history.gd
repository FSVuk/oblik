class_name StrokeHistory
extends RefCounted
## Snapshot-based undo (CLAUDE.md §8). One entry per stroke: a copy of the
## height Image of every region the brush touched, with the snapshot set
## extended live as a stroke crosses region borders. Redo entries are inverse
## snapshots captured at undo time. Terrain maps only — props stay outside
## this system by design (§7.5 fence).

signal depth_changed(undo_count: int, redo_count: int, cap: int)
signal terrain_modified

var _terrain: Terrain3D = null
var _cap: int = 32
var _undo_stack: Array[Dictionary] = []  # Vector2i -> Image (height map copy)
var _redo_stack: Array[Dictionary] = []
var _current: Dictionary = {}
var _stroking: bool = false


func setup(terrain: Terrain3D, cap: int) -> void:
	_terrain = terrain
	_cap = maxi(cap, 1)


func undo_count() -> int:
	return _undo_stack.size()


func begin_stroke() -> void:
	_stroking = true
	_current = {}


## Called before/during the stroke for the brush's current footprint —
## snapshots each region the first time the stroke reaches it (§8).
func capture_regions_under(center: Vector3, radius: float) -> void:
	if not _stroking:
		return
	for loc: Vector2i in _regions_overlapping(center, radius):
		if _current.has(loc):
			continue
		if not _terrain.data.has_region(loc):
			continue
		var region: Terrain3DRegion = _terrain.data.get_region(loc)
		_current[loc] = region.height_map.duplicate()


func end_stroke() -> void:
	_stroking = false
	if _current.is_empty():
		return
	_undo_stack.push_back(_current)
	_current = {}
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
	var snapshot: Dictionary = {}
	for loc: Vector2i in entry.keys():
		if _terrain.data.has_region(loc):
			snapshot[loc] = _terrain.data.get_region(loc).height_map.duplicate()
	return snapshot


func _restore(entry: Dictionary) -> void:
	for loc: Vector2i in entry.keys():
		if not _terrain.data.has_region(loc):
			continue
		var region: Terrain3DRegion = _terrain.data.get_region(loc)
		# duplicate() again: the region will keep editing the assigned Image
		# in place, and the history copy must stay pristine for redo cycles.
		region.set_map(Terrain3DRegion.TYPE_HEIGHT, (entry[loc] as Image).duplicate())
		region.modified = true
	_terrain.data.update_maps(Terrain3DRegion.TYPE_HEIGHT, true, false)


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
