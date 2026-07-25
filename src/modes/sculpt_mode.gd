class_name SculptMode
extends Node
## Sculpt mode (CLAUDE.md §9 M1): tool hotkeys, LMB strokes, cursor raycast.
## Routes everything through the brush/driver layer — no Terrain3D calls from
## UI, no UI knowledge in the brush (§10). Active only when main's mode
## coordinator says so (Tab toggles Sculpt ↔ Material, §9 M2).
##
## Frozen-track bindings (freeze at end of M2), kept OFF the WASD flight
## cluster per Alex (2026-07-25) and fully inert while RMB-flying:
## H raise, J lower, K smooth, L flatten-to-sampled, M mountains; [ ] size,
## Shift+[ ] strength; wheel when not flying = size (Shift: strength).
## Undo/redo/save chords are global and live in main.gd.

signal tool_changed(tool: TerrainEditorDriver.Tool)
signal void_clicked
signal notice(text: String)

const SIZE_STEP: float = 1.12
const STRENGTH_STEP: float = 1.12
const NO_HIT_THRESHOLD: float = 3.0e38
## Brush dabs can bleed slightly past the nominal radius.
const CAPTURE_MARGIN: float = 1.3

var _terrain: Terrain3D = null
var _camera: FlyCamera = null
var _brush: BrushState = null
var _driver: TerrainEditorDriver = null
var _history: StrokeHistory = null
var _ring: CursorRing = null

const RAMP_PENDING_COLOR := Color(1.0, 0.65, 0.2)
const IMAGE_TICK_EVERY: int = 2

var _active: bool = true
var _hit: Vector3 = Vector3.ZERO
var _hit_valid: bool = false
var _stroking: bool = false
var _tool: TerrainEditorDriver.Tool = TerrainEditorDriver.Tool.RAISE
var _ramp_a: Variant = null  # Vector3 while a ramp start point is pending
var _image_tick: int = 0
var _stroke_max_delta: float = 0.0
var _no_effect_hinted: Dictionary = {}  # tool -> true, once per session
var terrace_step: float = 4.0
var feather_width: float = 64.0

const NO_EFFECT_HINTS: Dictionary = {
	TerrainEditorDriver.Tool.TERRACE:
		"Terrace shapes EXISTING relief into benches — raise some hills first, then terrace them",
	TerrainEditorDriver.Tool.SHARPEN:
		"Sharpen amplifies EXISTING edges and peaks — flat ground has nothing to sharpen",
}


func setup(terrain: Terrain3D, camera: FlyCamera, brush: BrushState,
		driver: TerrainEditorDriver, history: StrokeHistory, ring: CursorRing) -> void:
	_terrain = terrain
	_camera = camera
	_brush = brush
	_driver = driver
	_history = history
	_ring = ring


## World switch (M5): reassign the terrain ref ONLY — setup() connects signals
## exactly once at boot and must never run twice.
func retarget(terrain: Terrain3D) -> void:
	if _stroking:
		_end_stroke()
	_terrain = terrain


## Mode activation: takes over the driver with this mode's brush and tool.
func set_active(active: bool) -> void:
	if _active == active:
		return
	if _stroking:
		_end_stroke()
	_active = active
	if _active:
		_driver.set_brush(_brush)
		_driver.set_tool(_tool)
	else:
		_ramp_a = null
		_ring.set_anchor(null)


func get_brush() -> BrushState:
	return _brush


func get_tool() -> TerrainEditorDriver.Tool:
	return _tool


func select_tool(tool: TerrainEditorDriver.Tool) -> void:
	if _stroking:
		_end_stroke()
	_ramp_a = null
	_ring.set_anchor(null)
	_tool = tool
	if _active:
		_driver.set_tool(tool)
	tool_changed.emit(tool)


## Image-space tools cap their footprint (GDScript per-texel cost).
func _effective_size() -> float:
	if _tool in TerrainEditorDriver.IMAGE_TOOLS:
		return minf(_brush.size, TerrainEditorDriver.IMAGE_TOOL_MAX_SIZE)
	return _brush.size


func _unhandled_input(event: InputEvent) -> void:
	if not _active or _terrain == null:
		return
	if event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event)


func _handle_key(key: InputEventKey) -> void:
	if not key.pressed or key.ctrl_pressed:
		return
	# The keyboard belongs to the fly camera while RMB is held.
	if _camera.is_flying():
		return
	if key.echo:
		if key.physical_keycode == KEY_BRACKETLEFT or key.physical_keycode == KEY_BRACKETRIGHT:
			_handle_bracket(key)
		return
	match key.physical_keycode:
		KEY_ESCAPE:
			if _ramp_a != null:
				_ramp_a = null
				_ring.set_anchor(null)
				notice.emit("Ramp cancelled")
				get_viewport().set_input_as_handled()
		KEY_H:
			select_tool(TerrainEditorDriver.Tool.RAISE)
		KEY_J:
			select_tool(TerrainEditorDriver.Tool.LOWER)
		KEY_K:
			select_tool(TerrainEditorDriver.Tool.SMOOTH)
		KEY_L:
			select_tool(TerrainEditorDriver.Tool.FLATTEN)
		KEY_M:
			select_tool(TerrainEditorDriver.Tool.MOUNTAIN)
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
			_handle_bracket(key)


func _handle_bracket(key: InputEventKey) -> void:
	var up: bool = key.physical_keycode == KEY_BRACKETRIGHT
	var factor: float = SIZE_STEP if up else 1.0 / SIZE_STEP
	if key.shift_pressed:
		_brush.scale_strength(factor)
	else:
		_brush.scale_size(factor)
	get_viewport().set_input_as_handled()


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if _camera.is_flying():
		if _stroking:
			_end_stroke()
		return
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if not _hit_valid:
					void_clicked.emit()
				elif _tool == TerrainEditorDriver.Tool.RAMP:
					_handle_ramp_click()
				else:
					_begin_stroke()
			elif _stroking:
				_end_stroke()
			get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				_wheel_adjust(mb.shift_pressed, true)
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				_wheel_adjust(mb.shift_pressed, false)


func _wheel_adjust(strength: bool, up: bool) -> void:
	var factor: float = (STRENGTH_STEP if up else 1.0 / STRENGTH_STEP)
	if strength:
		_brush.scale_strength(factor)
	else:
		_brush.scale_size(factor)
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not _active or _terrain == null:
		return
	_update_cursor()
	if _stroking:
		if _camera.is_flying():
			_end_stroke()
		elif _hit_valid:
			_history.capture_regions_under(_hit, _effective_size() * CAPTURE_MARGIN)
			if _tool in TerrainEditorDriver.IMAGE_TOOLS:
				_image_tick += 1
				if _image_tick % IMAGE_TICK_EVERY == 0:
					_stroke_max_delta = maxf(_stroke_max_delta, ImageBrushOps.apply_brush(
						_terrain,
						ImageBrushOps.Kind.TERRACE if _tool == TerrainEditorDriver.Tool.TERRACE
							else ImageBrushOps.Kind.SHARPEN,
						_hit, _effective_size() * 0.5, _brush.strength, _brush.gamma,
						terrace_step))
			elif _tool == TerrainEditorDriver.Tool.BLEND:
				# Multi-tap AVERAGE = iterated diffusion = wide effective kernel.
				for i: int in 4:
					_driver.stroke_to(_hit, _camera.rotation.y)
			else:
				_driver.stroke_to(_hit, _camera.rotation.y)


func _update_cursor() -> void:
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
	if _tool == TerrainEditorDriver.Tool.RAMP and _ramp_a != null:
		_ring.update_simple(_hit, _hit_valid, _brush.size, RAMP_PENDING_COLOR)
	else:
		_ring.update_state(_hit, _hit_valid, _effective_size(), _tool,
			_driver.get_brush_texture())


func _begin_stroke() -> void:
	_stroking = true
	_image_tick = 0
	_stroke_max_delta = 0.0
	_history.begin_stroke(TerrainEditorDriver.map_type_for(_tool))
	# Snapshot before the first edit touches the maps (§8).
	_history.capture_regions_under(_hit, _effective_size() * CAPTURE_MARGIN)
	if _tool in TerrainEditorDriver.IMAGE_TOOLS:
		_stroke_max_delta = ImageBrushOps.apply_brush(_terrain,
			ImageBrushOps.Kind.TERRACE if _tool == TerrainEditorDriver.Tool.TERRACE
				else ImageBrushOps.Kind.SHARPEN,
			_hit, _effective_size() * 0.5, _brush.strength, _brush.gamma, terrace_step)
	else:
		_driver.begin_stroke(_hit, _camera.rotation.y)


func _end_stroke() -> void:
	_stroking = false
	if not (_tool in TerrainEditorDriver.IMAGE_TOOLS):
		_driver.end_stroke()
	elif _stroke_max_delta < 0.03 and NO_EFFECT_HINTS.has(_tool) \
			and not _no_effect_hinted.get(_tool, false):
		# The stroke was a mathematical no-op — say why, once per session.
		_no_effect_hinted[_tool] = true
		notice.emit(NO_EFFECT_HINTS[_tool])
	_history.end_stroke()


## Ramp: first click anchors A, second click grades A→B (undo = one entry).
func _handle_ramp_click() -> void:
	if _ramp_a == null:
		_ramp_a = _hit
		_ring.set_anchor(_hit)
		notice.emit("Ramp start set — click the end point (Esc cancels)")
		return
	var a: Vector3 = _ramp_a
	var b: Vector3 = _hit
	_ramp_a = null
	_ring.set_anchor(null)
	if absf(a.y - b.y) < 0.5:
		notice.emit("Note: both ramp points are level (%.1f m) — Ramp grades between EXISTING heights, so raise one end for a visible slope" % a.y)
	_history.begin_stroke(Terrain3DRegion.TYPE_HEIGHT)
	var length: float = a.distance_to(b)
	var steps: int = maxi(int(length / 64.0) + 1, 2)
	for i: int in steps + 1:
		_history.capture_regions_under(a.lerp(b, float(i) / float(steps)),
			_brush.size * CAPTURE_MARGIN)
	_driver.apply_ramp(a, b, _camera.rotation.y)
	_history.end_stroke()
	notice.emit("Ramp applied — %.0f m" % length)


## Feather the seams of the region under the cursor (Blend tool button).
func apply_feather() -> void:
	if not _hit_valid:
		notice.emit("Aim at a region to feather its edges")
		return
	var span: float = float(_terrain.region_size) * _terrain.vertex_spacing
	var loc := Vector2i(floori(_hit.x / span), floori(_hit.z / span))
	var neighbors: int = 0
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _terrain.data.has_region(loc + dir):
			neighbors += 1
	if neighbors == 0:
		notice.emit("Region (%d, %d) has no existing neighbors to blend against" % [loc.x, loc.y])
		return
	_history.begin_stroke(Terrain3DRegion.TYPE_HEIGHT)
	var center := Vector3((float(loc.x) + 0.5) * span, 0.0, (float(loc.y) + 0.5) * span)
	_history.capture_regions_under(center, span * 1.1)  # region + all neighbors
	var edges: int = ImageBrushOps.feather_seam(_terrain, loc, feather_width)
	_history.end_stroke()
	notice.emit("Feathered %d edge(s) of region (%d, %d) — %.0f m blend" % [
		edges, loc.x, loc.y, feather_width])


## Test hooks: drive the real click paths with synthetic cursor positions.
func debug_ramp(a: Vector3, b: Vector3) -> void:
	select_tool(TerrainEditorDriver.Tool.RAMP)
	_hit = a
	_hit_valid = true
	_handle_ramp_click()
	_hit = b
	_handle_ramp_click()


func debug_feather(at: Vector3) -> void:
	_hit = at
	_hit_valid = true
	apply_feather()


## Test hook: drives the exact begin/tick/end code path with synthetic cursor
## positions. Used by the scripted stroke test (`stroketest=` arg).
func debug_stroke(tool: TerrainEditorDriver.Tool, from_ws: Vector3, to_ws: Vector3,
		frames: int) -> void:
	select_tool(tool)
	_hit = from_ws
	_hit_valid = true
	_begin_stroke()
	for i: int in frames:
		await get_tree().process_frame
		_hit = from_ws.lerp(to_ws, float(i + 1) / float(frames))
		_history.capture_regions_under(_hit, _brush.size * CAPTURE_MARGIN)
		_driver.stroke_to(_hit, _camera.rotation.y)
	_end_stroke()
