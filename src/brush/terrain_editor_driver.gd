class_name TerrainEditorDriver
extends RefCounted
## The only place that talks to Terrain3DEditor (CLAUDE.md §10: UI never calls
## Terrain3D directly). Tool/operation mapping and brush_data keys verified
## against the vendored 1.0.2 plugin sources (toolbar.gd, ui.gd, editor_plugin.gd):
## raise/lower = SCULPT ADD/SUBTRACT, smooth = SCULPT AVERAGE, flatten = HEIGHT
## ADD with a sampled "height", base paint = TEXTURE REPLACE, overlay spray =
## TEXTURE ADD, tint = COLOR ADD (SUBTRACT erases); stroke = start_operation →
## operate(pos, camera_y_rotation) → stop_operation.

## Append-only: persisted tool ints must stay valid. RAMP/TERRACE/SHARPEN/BLEND
## added post-M5 (Alex, 2026-07-25) — button-only tools, no hotkeys.
enum Tool { RAISE, LOWER, SMOOTH, FLATTEN, MOUNTAIN, PAINT_BASE, SPRAY_OVERLAY, TINT,
	RAMP, TERRACE, SHARPEN, BLEND }

## Terrace and Sharpen run in GDScript image space — cap their footprint.
const IMAGE_TOOLS: Array = [Tool.TERRACE, Tool.SHARPEN]
const IMAGE_TOOL_MAX_SIZE: float = 128.0
const BLEND_STRENGTH_SCALE: float = 3.0
const RAMP_STEP_FRACTION: float = 0.2

## Mountains move far more material per dab than hand-sculpting tools.
const MOUNTAIN_STRENGTH_SCALE: float = 4.0
const MOUNTAIN_JITTER: float = 0.5

var selected_material_id: int = 0
var tint_color: Color = Color(0.8, 0.35, 0.25)

var _editor: Terrain3DEditor = null
var _terrain: Terrain3D = null
var _brush: BrushState = null
var _tool: Tool = Tool.RAISE
var _circle: Array = []
var _mountains: Array = []
var _mountain_index: int = 0
var _flatten_height: float = 0.0
var _tint_erase: bool = false
var _stroking: bool = false
var _ramp_points: Array = []  # [Vector3 a, Vector3 b] only while applying a ramp


func setup(terrain: Terrain3D, brush: BrushState) -> void:
	_terrain = terrain
	_circle = BrushShapes.make_circle()
	_mountains = BrushShapes.make_mountain_variants()
	_editor = Terrain3DEditor.new()
	_editor.set_terrain(terrain)
	set_brush(brush)


## World switch (M5): a FRESH Terrain3DEditor per world. Re-pointing the old
## one with set_terrain proved unreliable once its previous terrain was freed
## (strokes silently no-op) — recreate instead. Terrain3DEditor is a plain
## Object (the plugin calls editor.free() itself), so free the old one.
func retarget(terrain: Terrain3D) -> void:
	end_stroke()
	_terrain = terrain
	if _editor != null:
		_editor.free()
	_editor = Terrain3DEditor.new()
	_editor.set_terrain(terrain)
	_apply()


## Swaps the active BrushState — each mode keeps its own size/strength (§9 M2).
func set_brush(brush: BrushState) -> void:
	if _brush == brush:
		return
	if _brush != null and _brush.changed.is_connected(_apply):
		_brush.changed.disconnect(_apply)
	_brush = brush
	_brush.changed.connect(_apply)
	_apply()


func get_tool() -> Tool:
	return _tool


func set_tool(tool: Tool) -> void:
	if _stroking:
		end_stroke()
	_tool = tool
	_apply()


## The map type this tool's strokes edit — drives undo snapshots (§8).
static func map_type_for(tool: Tool) -> int:
	match tool:
		Tool.PAINT_BASE, Tool.SPRAY_OVERLAY:
			return Terrain3DRegion.TYPE_CONTROL
		Tool.TINT:
			return Terrain3DRegion.TYPE_COLOR
		_:
			return Terrain3DRegion.TYPE_HEIGHT


## The texture of the currently active brush shape (circle, or the live
## mountain variant) — used by the cursor so the footprint shown is real.
func get_brush_texture() -> Texture2D:
	if _tool == Tool.MOUNTAIN:
		return _mountains[_mountain_index][1]
	return _circle[1]


func set_selected_material(id: int) -> void:
	selected_material_id = clampi(id, 0, MaterialDef.MAX_ID)
	_apply()


func set_tint_color(color: Color) -> void:
	tint_color = color
	_apply()


func is_stroking() -> bool:
	return _stroking


## `erase` applies to TINT only (Ctrl+drag removes tint, plugin convention).
func begin_stroke(pos: Vector3, camera_y_rotation: float, erase: bool = false) -> void:
	if _editor == null or _stroking:
		return
	_tint_erase = erase
	if _tool == Tool.MOUNTAIN:
		_mountain_index = (_mountain_index + 1) % _mountains.size()
	elif _tool == Tool.FLATTEN:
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
		Tool.RAISE:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.ADD)
		Tool.LOWER:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.SUBTRACT)
		Tool.SMOOTH:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.AVERAGE)
		Tool.FLATTEN:
			_editor.set_tool(Terrain3DEditor.HEIGHT)
			_editor.set_operation(Terrain3DEditor.ADD)
		Tool.MOUNTAIN:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.ADD)
		Tool.PAINT_BASE:
			_editor.set_tool(Terrain3DEditor.TEXTURE)
			_editor.set_operation(Terrain3DEditor.REPLACE)
		Tool.SPRAY_OVERLAY:
			_editor.set_tool(Terrain3DEditor.TEXTURE)
			_editor.set_operation(Terrain3DEditor.ADD)
		Tool.TINT:
			_editor.set_tool(Terrain3DEditor.COLOR)
			_editor.set_operation(
				Terrain3DEditor.SUBTRACT if _tint_erase else Terrain3DEditor.ADD)
		Tool.RAMP:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.GRADIENT)
		Tool.BLEND:
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.AVERAGE)
		Tool.TERRACE, Tool.SHARPEN:
			# Image-space tools never drive the engine; park it on a no-op-ish
			# state so stray calls stay harmless.
			_editor.set_tool(Terrain3DEditor.SCULPT)
			_editor.set_operation(Terrain3DEditor.AVERAGE)
	_editor.set_brush_data(_build_brush_data())


## Two-point ramp (engine GRADIENT): replicates the plugin's
## gradient_operation_builder walk between the picked points.
func apply_ramp(a: Vector3, b: Vector3, camera_y_rotation: float) -> void:
	if _editor == null or _stroking or a.distance_to(b) < 0.5:
		return
	_ramp_points = [a, b]
	_apply()
	var dir: Vector3 = (b - a).normalized()
	var pos: Vector3 = a
	_editor.start_operation(a)
	while dir.dot(b - pos) > 0.0:
		_editor.operate(pos, camera_y_rotation)
		pos += dir * _brush.size * RAMP_STEP_FRACTION
	_editor.operate(b, camera_y_rotation)
	_editor.stop_operation()
	_ramp_points = []
	_apply()


func _build_brush_data() -> Dictionary:
	var mountain: bool = _tool == Tool.MOUNTAIN
	var shape: Array = _mountains[_mountain_index] if mountain else _circle
	# BrushState keeps a human 0-2 scale; the engine expects percent (the
	# plugin's strength slider is 1-100, ALLOW_LARGER) — so 0.33 ≈ editor default.
	var strength_scale: float = 1.0
	if mountain:
		strength_scale = MOUNTAIN_STRENGTH_SCALE
	elif _tool == Tool.BLEND:
		strength_scale = BLEND_STRENGTH_SCALE
	var strength: float = _brush.strength * 100.0 * strength_scale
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
		"gradient_points": _ramp_points if not _ramp_points.is_empty() else [],
		"drawable": false,
		"enable_texture": true,
		"asset_id": selected_material_id,
		# Full-range slope = no slope filtering (plugin default Vector2(0, 90)).
		"slope": Vector2(0.0, 90.0),
		"enable_angle": false,
		"angle": 0.0,
		"dynamic_angle": false,
		"enable_scale": false,
		"scale": 0.0,
		"color": tint_color,
		"roughness": 0.0,
		"texture_filter": false,
		"margin": 0,
		"mouse_pressure": 1.0,
		"crosshair_threshold": 0.0,
	}
