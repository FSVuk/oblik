class_name Autosave
extends Node
## Never lose work (CLAUDE.md §2.1): interval timer + a short debounce after the
## last stroke + on-quit + manual Ctrl+S, all funneling into one dirty-guarded
## save. Terrain3D only writes regions flagged `modified`, so saves stay cheap.

signal saved(modified_regions: int, manual: bool)

const STROKE_DEBOUNCE_SECONDS: float = 20.0

var _terrain: Terrain3D = null
var _world_dir: String = ""
var _dirty: bool = false
var _interval_timer: Timer = null
var _debounce_timer: Timer = null
## Called before the actual disk write (session backup rotation, M5).
var backup_hook: Callable = Callable()


func setup(terrain: Terrain3D, world_dir: String, interval_minutes: float) -> void:
	_terrain = terrain
	_world_dir = world_dir
	if interval_minutes > 0.0:
		_interval_timer = Timer.new()
		_interval_timer.wait_time = interval_minutes * 60.0
		_interval_timer.autostart = true
		_interval_timer.timeout.connect(func() -> void: save_now())
		add_child(_interval_timer)
	_debounce_timer = Timer.new()
	_debounce_timer.one_shot = true
	_debounce_timer.wait_time = STROKE_DEBOUNCE_SECONDS
	_debounce_timer.timeout.connect(func() -> void: save_now())
	add_child(_debounce_timer)


## World switch (M5): reassign refs ONLY — never re-run setup(), it would
## add_child a duplicate pair of timers.
func retarget(terrain: Terrain3D, world_dir: String) -> void:
	_terrain = terrain
	_world_dir = world_dir
	_dirty = false
	if _debounce_timer != null:
		_debounce_timer.stop()
	if _interval_timer != null:
		_interval_timer.start()


func is_dirty() -> bool:
	return _dirty


## Any disk-worthy change (stroke end, undo, redo) lands here.
func mark_dirty() -> void:
	_dirty = true
	_debounce_timer.start()


func save_now(manual: bool = false) -> int:
	if _terrain == null or not _dirty:
		if manual:
			saved.emit(0, true)
		return 0
	var modified_count: int = 0
	for loc: Vector2i in _terrain.data.get_region_locations():
		if _terrain.data.get_region(loc).modified:
			modified_count += 1
	if backup_hook.is_valid():
		backup_hook.call()
	_terrain.data.save_directory(_world_dir)
	_dirty = false
	saved.emit(modified_count, manual)
	return modified_count
