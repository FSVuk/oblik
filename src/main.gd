extends Node3D
## App shell (CLAUDE.md §5): thin coordinator wiring settings → world →
## materials → camera → modes → UI. No terrain or brush logic lives here.
## Owns the Tab mode toggle (Sculpt ↔ Material, §9 M2) and the global
## undo/redo/save chords.
##
## Hidden test hooks (`--` user args):
##   screenshot=<abs>  [screenshot2=<abs>]  [warpmouse=1]  — render + capture
##   stroketest=<report path>  — scripted sculpt verification (M1)
##   painttest=<report path>   — scripted paint/tint verification (M2)

const SCREENSHOT_FRAME: int = 150
const SCREENSHOT2_FRAME: int = 500

const MODE_SCULPT: int = 0
const MODE_MATERIAL: int = 1

var _settings: AppSettings
var _terrain: Terrain3D
var _registry: MaterialsRegistry
var _game_env: Environment
var _neutral_env: Environment
var _sculpt_brush: BrushState
var _material_brush: BrushState
var _driver: TerrainEditorDriver
var _history: StrokeHistory
var _mode: int = MODE_SCULPT
var _screenshot_path: String = ""
var _screenshot2_path: String = ""
var _stroketest_path: String = ""
var _painttest_path: String = ""
var _warp_mouse: bool = false
var _frame_count: int = 0

@onready var _camera: FlyCamera = $FlyCamera
@onready var _sun: DirectionalLight3D = $Sun
@onready var _world_env: WorldEnvironment = $WorldEnv
@onready var _cursor_ring: CursorRing = $CursorRing
@onready var _sculpt_mode: SculptMode = $SculptMode
@onready var _material_mode: MaterialMode = $MaterialMode
@onready var _autosave: Autosave = $Autosave
@onready var _panel: LookLabPanel = $UI/LookLabPanel
@onready var _palette: PaletteDock = $UI/RightDock/Column/PaletteDock
@onready var _manager: MaterialManager = $UI/RightDock/Column/MaterialManager
@onready var _sculpt_panel: SculptPanel = $UI/SculptPanel
@onready var _material_panel: MaterialPanel = $UI/MaterialPanel
@onready var _toasts: Toasts = $UI/Toasts


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	_settings = AppSettings.load_or_create()

	_sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	_sun.light_energy = 1.15
	_sun.light_color = Color("#fff0da")
	_sun.shadow_enabled = true
	_game_env = EnvironmentBuilder.build_game_env()
	_neutral_env = EnvironmentBuilder.build_neutral_env()

	_camera.apply_saved_state(_settings)
	_camera.speed_changed.connect(_panel.set_camera_speed)

	var opened: WorldIO.OpenResult = WorldIO.open_or_create(_settings, self)
	if opened.terrain == null:
		_toasts.show_toast("Could not open world at %s — check settings.json" % _settings.world_data_path, true)
		_apply_look_state(_settings.ll_nearest_filter, _settings.ll_environment_on, _settings.ll_fog_on)
		return
	_terrain = opened.terrain
	_terrain.set_camera(_camera)

	_registry = MaterialsRegistry.new()
	_registry.name = "MaterialsRegistry"
	_registry.setup(_settings.world_data_path, _terrain)
	add_child(_registry)
	_registry.materials_changed.connect(_on_materials_changed)
	_registry.load_warning.connect(func(msg: String) -> void: _toasts.show_toast(msg, true))

	if not _settings.has_camera_transform:
		_camera.set_start_transform(WorldIO.default_camera_transform(_terrain))

	_setup_editing()
	_registry.load_and_apply()

	_panel.init_state(
		_settings.ll_nearest_filter,
		_settings.ll_environment_on,
		_settings.ll_fog_on,
		_settings.ll_vertex_spacing
	)
	_panel.nearest_toggled.connect(_on_nearest_toggled)
	_panel.environment_toggled.connect(_on_environment_toggled)
	_panel.fog_toggled.connect(_on_fog_toggled)
	_panel.spacing_selected.connect(_on_spacing_selected)
	_panel.set_camera_speed(_camera.move_speed)
	_apply_look_state(_settings.ll_nearest_filter, _settings.ll_environment_on, _settings.ll_fog_on)
	_refresh_world_info()

	_toasts.show_toast(
		"Created world — 1 region imported" if opened.created
		else "Opened world — %d region(s)" % opened.region_count
	)

	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("screenshot2="):
			_screenshot2_path = arg.trim_prefix("screenshot2=")
		elif arg.begins_with("screenshot="):
			_screenshot_path = arg.trim_prefix("screenshot=")
		elif arg.begins_with("stroketest="):
			_stroketest_path = arg.trim_prefix("stroketest=")
		elif arg.begins_with("painttest="):
			_painttest_path = arg.trim_prefix("painttest=")
		elif arg == "warpmouse=1":
			_warp_mouse = true
	if not _stroketest_path.is_empty():
		_run_stroke_test.call_deferred()
	if not _painttest_path.is_empty():
		_run_paint_test.call_deferred()


func _setup_editing() -> void:
	_sculpt_brush = BrushState.new()
	_sculpt_brush.size = _settings.sculpt_size
	_sculpt_brush.strength = _settings.sculpt_strength
	_sculpt_brush.gamma = _settings.sculpt_gamma
	_material_brush = BrushState.new()
	_material_brush.size = _settings.mat_size
	_material_brush.strength = _settings.mat_strength
	_material_brush.gamma = _settings.mat_gamma

	_driver = TerrainEditorDriver.new()
	_driver.setup(_terrain, _sculpt_brush)
	_driver.set_tint_color(_settings.tint_color)

	_history = StrokeHistory.new()
	_history.setup(_terrain, _settings.undo_history)

	_autosave.setup(_terrain, _settings.world_data_path, _settings.autosave_minutes)
	_cursor_ring.setup(_terrain)
	_sculpt_mode.setup(_terrain, _camera, _sculpt_brush, _driver, _history, _cursor_ring)
	_material_mode.setup(_terrain, _camera, _material_brush, _driver, _history,
		_cursor_ring, _registry)
	_manager.setup(_registry)

	_sculpt_mode.select_tool(_settings.sculpt_tool as TerrainEditorDriver.Tool)
	_material_mode.select_tool(_settings.mat_tool as TerrainEditorDriver.Tool)
	_material_mode.select_material(_settings.selected_material)

	_history.depth_changed.connect(func(u: int, r: int, cap: int) -> void:
		_sculpt_panel.set_history(u, r, cap)
		_material_panel.set_history(u, r, cap))
	_history.terrain_modified.connect(func() -> void:
		_autosave.mark_dirty()
		_sculpt_panel.set_dirty(true)
		_material_panel.set_dirty(true))
	_autosave.saved.connect(_on_saved)

	_sculpt_mode.tool_changed.connect(_sculpt_panel.sync_tool)
	_sculpt_panel.tool_selected.connect(_sculpt_mode.select_tool)
	_sculpt_panel.size_changed.connect(func(v: float) -> void: _sculpt_brush.size = v)
	_sculpt_panel.strength_changed.connect(func(v: float) -> void: _sculpt_brush.strength = v)
	_sculpt_panel.gamma_changed.connect(func(v: float) -> void: _sculpt_brush.gamma = v)
	_sculpt_brush.changed.connect(func() -> void: _sculpt_panel.sync_brush(_sculpt_brush))

	_material_mode.tool_changed.connect(_material_panel.sync_tool)
	_material_mode.material_selected.connect(_on_material_selected)
	_material_panel.tool_selected.connect(_material_mode.select_tool)
	_material_panel.size_changed.connect(func(v: float) -> void: _material_brush.size = v)
	_material_panel.strength_changed.connect(func(v: float) -> void: _material_brush.strength = v)
	_material_panel.gamma_changed.connect(func(v: float) -> void: _material_brush.gamma = v)
	_material_panel.tint_color_changed.connect(_on_tint_color_changed)
	_material_brush.changed.connect(func() -> void: _material_panel.sync_brush(_material_brush))

	# Clicking a material means "I want to paint with it" — switch modes too.
	_palette.material_clicked.connect(func(id: int) -> void:
		_material_mode.select_material(id)
		if _mode != MODE_MATERIAL:
			_set_mode(MODE_MATERIAL))
	_manager.changed_selection_request.connect(func(id: int) -> void:
		_material_mode.select_material(id)
		if _mode != MODE_MATERIAL:
			_set_mode(MODE_MATERIAL))

	_sculpt_panel.sync_brush(_sculpt_brush)
	_sculpt_panel.sync_tool(_sculpt_mode.get_tool())
	_material_panel.sync_brush(_material_brush)
	_material_panel.sync_tool(_material_mode.get_tool())
	_material_panel.sync_tint_color(_settings.tint_color)
	_sculpt_panel.set_history(0, 0, _settings.undo_history)
	_material_panel.set_history(0, 0, _settings.undo_history)

	_set_mode(_settings.active_mode)


func _set_mode(mode: int) -> void:
	_mode = mode
	_sculpt_mode.set_active(mode == MODE_SCULPT)
	_material_mode.set_active(mode == MODE_MATERIAL)
	_sculpt_panel.visible = mode == MODE_SCULPT
	_material_panel.visible = mode == MODE_MATERIAL


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event
	if not key.pressed or key.echo or _terrain == null:
		return
	if key.ctrl_pressed:
		match key.physical_keycode:
			KEY_Z:
				if key.shift_pressed:
					_history.redo()
				else:
					_history.undo()
				get_viewport().set_input_as_handled()
			KEY_Y:
				_history.redo()
				get_viewport().set_input_as_handled()
			KEY_S:
				_autosave.save_now(true)
				get_viewport().set_input_as_handled()
		return
	if key.physical_keycode == KEY_TAB and not _camera.is_flying() and not _driver.is_stroking():
		_set_mode(MODE_MATERIAL if _mode == MODE_SCULPT else MODE_SCULPT)
		get_viewport().set_input_as_handled()


func _on_material_selected(id: int) -> void:
	_palette.set_selection(id)
	_manager.show_material(_registry.get_def(id))
	_driver.set_selected_material(id)


func _on_tint_color_changed(color: Color) -> void:
	_driver.set_tint_color(color)


func _on_saved(modified_regions: int, manual: bool) -> void:
	_sculpt_panel.set_dirty(false)
	_material_panel.set_dirty(false)
	if manual and modified_regions == 0:
		_toasts.show_toast("Nothing to save")
	elif manual:
		_toasts.show_toast("Saved — %d region(s)" % modified_regions)
	else:
		_toasts.show_toast("Autosaved — %d region(s)" % modified_regions)


func _process(_delta: float) -> void:
	if _screenshot_path.is_empty():
		return
	_frame_count += 1
	if _warp_mouse and _frame_count == 90:
		Input.warp_mouse(get_viewport().get_visible_rect().size * 0.5 + Vector2(120, 120))
	if _frame_count == SCREENSHOT_FRAME:
		_save_screenshot(_screenshot_path)
		if _screenshot2_path.is_empty():
			_shutdown()
	elif _frame_count == SCREENSHOT2_FRAME and not _screenshot2_path.is_empty():
		_save_screenshot(_screenshot2_path)
		_shutdown()


func _save_screenshot(path: String) -> void:
	var img: Image = get_viewport().get_texture().get_image()
	var err: Error = img.save_png(path)
	print("Zemljar screenshot -> %s (%s)" % [path, error_string(err)])


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_shutdown()


func _shutdown() -> void:
	if _autosave != null:
		_autosave.save_now()
	if _settings != null:
		_camera.write_state_to(_settings)
		var look: Dictionary = _panel.current_state()
		_settings.ll_nearest_filter = look["nearest"]
		_settings.ll_environment_on = look["environment"]
		_settings.ll_fog_on = look["fog"]
		_settings.ll_vertex_spacing = look["spacing"]
		if _driver != null:
			_settings.active_mode = _mode
			_settings.sculpt_tool = _sculpt_mode.get_tool()
			_settings.sculpt_size = _sculpt_brush.size
			_settings.sculpt_strength = _sculpt_brush.strength
			_settings.sculpt_gamma = _sculpt_brush.gamma
			_settings.mat_tool = _material_mode.get_tool()
			_settings.mat_size = _material_brush.size
			_settings.mat_strength = _material_brush.strength
			_settings.mat_gamma = _material_brush.gamma
			_settings.selected_material = _material_mode.get_selected_id()
			_settings.tint_color = _driver.tint_color
		_settings.save()
	get_tree().quit()


## Scripted M1 verification (`stroketest=<report path>`).
func _run_stroke_test() -> void:
	for i: int in 40:
		await get_tree().process_frame
	var probes: Dictionary = {
		"raise": Vector3(400, 0, 400),
		"lower": Vector3(620, 0, 620),
		"mountain": Vector3(300, 0, 760),
		"flatten": Vector3(500, 0, 450),
	}
	var report: Dictionary = {"fps_min": 9999.0}
	var sample := func(label: String) -> void:
		var d: Dictionary = {}
		for key: String in probes.keys():
			d[key] = _terrain.data.get_height(probes[key])
		report[label] = d

	_set_mode(MODE_SCULPT)
	sample.call("before")
	_sculpt_brush.size = 60.0
	_sculpt_brush.strength = 1.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(380, 0, 380), Vector3(420, 0, 420), 30)
	report["fps_min"] = minf(report["fps_min"], Engine.get_frames_per_second())
	sample.call("after_raise")
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.LOWER,
		Vector3(600, 0, 600), Vector3(640, 0, 640), 30)
	sample.call("after_lower")
	_sculpt_brush.size = 120.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.MOUNTAIN,
		Vector3(260, 0, 720), Vector3(340, 0, 800), 40)
	report["fps_min"] = minf(report["fps_min"], Engine.get_frames_per_second())
	sample.call("after_mountain")
	_sculpt_brush.size = 80.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.FLATTEN,
		Vector3(460, 0, 410), Vector3(540, 0, 490), 30)
	sample.call("after_strokes")

	_history.undo()
	_history.undo()
	sample.call("after_undo2")
	_history.redo()
	sample.call("after_redo")
	report["undo_depth_final"] = _history.undo_count()
	report["saved_regions"] = _autosave.save_now()
	_write_report(_stroketest_path, report)
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(_stroketest_path + ".png")
	_shutdown()


## Scripted M2 verification (`painttest=<report path>`): paints base across a
## region border, sprays an overlay, tints, then checks control/color map
## values, undo-exactness, and save. Creates the second blank region (0,1) if
## missing — also the acceptance-test enabler until M3's region UI.
func _run_paint_test() -> void:
	for i: int in 40:
		await get_tree().process_frame
	var report: Dictionary = {}
	if not _terrain.data.has_region(Vector2i(0, 1)):
		_terrain.data.add_region_blank(Vector2i(0, 1), true)
		report["created_region"] = true
	var probes: Dictionary = {
		"base_a": Vector3(500, 0, 975),
		"base_b": Vector3(500, 0, 1075),
		"spray": Vector3(450, 0, 900),
		"tint": Vector3(400, 0, 850),
	}
	var sample := func(label: String) -> void:
		report[label] = {
			"base_a_id": _terrain.data.get_control_base_id(probes["base_a"]),
			"base_b_id": _terrain.data.get_control_base_id(probes["base_b"]),
			"spray_overlay_id": _terrain.data.get_control_overlay_id(probes["spray"]),
			"spray_blend": _terrain.data.get_control_blend(probes["spray"]),
			"tint_color": _terrain.data.get_color(probes["tint"]).to_html(false),
		}

	_set_mode(MODE_MATERIAL)
	sample.call("before")
	_material_brush.size = 40.0
	_material_brush.strength = 1.0
	_material_mode.select_material(4)  # road_packed
	await _material_mode.debug_stroke(TerrainEditorDriver.Tool.PAINT_BASE,
		Vector3(500, 0, 940), Vector3(500, 0, 1110), 40)
	_material_mode.select_material(2)  # rock
	await _material_mode.debug_stroke(TerrainEditorDriver.Tool.SPRAY_OVERLAY,
		Vector3(420, 0, 900), Vector3(480, 0, 900), 30)
	_driver.set_tint_color(Color(0.85, 0.2, 0.15))
	await _material_mode.debug_stroke(TerrainEditorDriver.Tool.TINT,
		Vector3(380, 0, 850), Vector3(420, 0, 850), 30)
	sample.call("after_strokes")

	_history.undo()
	_history.undo()
	_history.undo()
	sample.call("after_undo3")
	_history.redo()
	sample.call("after_redo_paint")
	report["undo_depth_final"] = _history.undo_count()
	report["saved_regions"] = _autosave.save_now()
	_write_report(_painttest_path, report)
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(_painttest_path + ".png")
	_shutdown()


func _write_report(path: String, report: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  "))
		file.close()


func _on_materials_changed(defs: Array[MaterialDef]) -> void:
	_palette.rebuild(defs, _registry, _material_mode.hotkey_materials())
	_palette.set_selection(_material_mode.get_selected_id())
	_manager.show_material(_registry.get_def(_material_mode.get_selected_id()))
	_toasts.show_toast("materials.json — %d material(s) loaded" % defs.size())


func _on_nearest_toggled(enabled: bool) -> void:
	if _terrain != null:
		_terrain.material.texture_filtering = (
			Terrain3DMaterial.NEAREST if enabled else Terrain3DMaterial.LINEAR
		)


func _on_environment_toggled(enabled: bool) -> void:
	_world_env.environment = _game_env if enabled else _neutral_env


func _on_fog_toggled(enabled: bool) -> void:
	_game_env.fog_enabled = enabled


func _on_spacing_selected(spacing: float) -> void:
	if _terrain == null:
		return
	_terrain.vertex_spacing = spacing
	_refresh_world_info()
	_toasts.show_toast("Vertex spacing %.1f m — look-test only, world rescales laterally" % spacing, true)


func _apply_look_state(nearest: bool, environment_on: bool, fog_on: bool) -> void:
	_on_nearest_toggled(nearest)
	_on_environment_toggled(environment_on)
	_on_fog_toggled(fog_on)


func _refresh_world_info() -> void:
	if _terrain == null:
		return
	_panel.set_world_info("regions %d · spacing %.1f m · %s" % [
		_terrain.data.get_region_count(),
		_terrain.vertex_spacing,
		_settings.world_data_path.get_file() if not _settings.world_data_path.get_file().is_empty()
			else _settings.world_data_path,
	])
