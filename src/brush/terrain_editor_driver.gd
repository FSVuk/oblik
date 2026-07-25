class_name TerrainEditorDriver
extends RefCounted
## The only place that talks to Terrain3DEditor (CLAUDE.md §10: UI never calls
## Terrain3D directly). Tool/operation mapping and brush_data keys verified
## against the vendored 1.0.2 plugin sources (toolbar.gd, ui.gd, editor_plugin.gd):
## raise/lower = SCULPT ADD/SUBTRACT, smooth = SCULPT AVERAGE, flatten = HEIGHT
## ADD with a sampled "height", stroke = start_operation → operate(pos,
## camera_y_rotation) → stop_operation.

enum SculptTool { RAISE, LOWER, SMOOTH, FLATTEN, MOUNTAIN }

## Mountains move far more material per dab than hand-sculpting tools.
const MOUNTAIN_STRENGTH_SCALE: float = 4.0
const MOUNTAIN_JITTER: float = 0.5

var _editor: Terrain3DEditor = null
var _terrain: Terrain3D = null
var _brush: BrushState = null
var _tool: SculptTool = SculptTool.RAISE
var _circle: Array = []
var _mountains: Array = []
var _mountain_index: int = 0
var _flatten_height: float = 0.0
var _stroking: bool = false


func setup(terrain: Terrain3D, brush: BrushState) -> void:
	_terrain = terrain
	_brush = brush
	_circle = BrushShapes.make_circle()
	_mountains = BrushShapes.make_mountain_variants()
	_editor = Terrain3DEditor.new()
	_editor.set_terrain(terrain)
	_brush.changed.connect(_apply)
	_apply()


func get_tool() -> SculptTool:
	return _tool


## The texture of the currently active brush shape (circle, or the live
## mountain variant) — used by the cursor decal so the footprint shown is real.
func get_brush_texture() -> Texture2D:
	if _tool == SculptTool.MOUNTAIN:
		return _mountains[_mountain_index][1]
	return _circle[1]


func set_tool(tool: SculptTool) -> void:
	if _stroking:
		end_stroke()
	_tool = tool
	_apply()


func is_stroking() -> bool:
	return _stroking


func begin_stroke(pos: Vector3, camera_y_rotation: float) -> void:
	if _editor == null or _stroking:
		return
	if _tool == SculptTool.MOUNTAIN:
		_mountain_index = (_mountain_index + 1) % _mountains.size()
		_apply()
	elif _tool == SculptTool.FLATTEN:
		var h: float = _terrain.data.get_height(pos)
		_flatten_height = 0.0 if is_nan(h) else h
		_apply()
	_stroking = true
	_editor.start_operation(pos)
	_editor.operate(pos, camera_y_rotation)


func stroke_to(pos: Vector3, camera_y_rotation: float) -> void:
	if _stroking:
		_editor.operate(pos, camera_y_rotation)


func end_stroke() -> void:
	if _stroking:
		_editor.stop_operation()
		_stroking = false


func _apply() -> void:
	if _editor == null:
		return
	match _tool:
		SculptTool.RAISE:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.ADD)
		SculptTool.LOWER:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.SUBTRACT)
		SculptTool.SMOOTH:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.AVERAGE)
		SculptTool.FLATTEN:
			_editor.set_tool(Terrain3DEditor.HEIGHT)
			_editor.set_operation(Terrain3DEditor.ADD)
		SculptTool.MOUNTAIN:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.ADD)
	_editor.set_brush_data(_build_brush_data())


func _build_brush_data() -> Dictionary:
	var mountain: bool = _tool == SculptTool.MOUNTAIN
	var shape: Array = _mountains[_mountain_index] if mountain else _circle
	# BrushState keeps a human 0-2 scale; the engine expects percent (the
	# plugin's strength slider is 1-100, ALLOW_LARGER) — so 0.33 ≈ editor default.
	var strength: float = _brush.strength * 100.0 * (MOUNTAIN_STRENGTH_SCALE if mountain else 1.0)
	return {
		"size": _brush.size,
		"strength": strength,
		"gamma": _brush.gamma,
		"jitter": MOUNTAIN_JITTER if mountain else 0.0,
		"height": _flatten_height,
		"brush": shape,
		"invert": false,
		"align_to_view": false,
		"show_cursor_while_painting": true,
		# Region lifecycle is explicit and arrives in M3 — never create regions
		# as a sculpting side effect.
		"auto_regions": false,
		"gradient_points": [],
		"drawable": false,
		"enable_texture": true,
		"asset_id": 0,
		"mouse_pressure": 1.0,
		"crosshair_threshold": 0.0,
	}
