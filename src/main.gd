extends Node3D
## App shell (CLAUDE.md §5): thin coordinator wiring settings → world → materials
## → camera → Look Lab UI. No terrain or brush logic lives here.
##
## Hidden test hook: `zemljar -- screenshot=<abs path>` renders ~150 frames,
## saves the viewport to <abs path>, then quits through the normal save path.
## An optional `screenshot2=<abs path>` keeps the app alive until frame 500 and
## saves a second shot first — used to verify materials.json hot-reload.

const SCREENSHOT_FRAME: int = 150
const SCREENSHOT2_FRAME: int = 500

var _settings: AppSettings
var _terrain: Terrain3D
var _registry: MaterialsRegistry
var _game_env: Environment
var _neutral_env: Environment
var _brush: BrushState
var _driver: TerrainEditorDriver
var _history: StrokeHistory
var _screenshot_path: String = ""
var _screenshot2_path: String = ""
var _stroketest_path: String = ""
var _warp_mouse: bool = false
var _frame_count: int = 0

@onready var _camera: FlyCamera = $FlyCamera
@onready var _sun: DirectionalLight3D = $Sun
@onready var _world_env: WorldEnvironment = $WorldEnv
@onready var _cursor_ring: CursorRing = $CursorRing
@onready var _sculpt_mode: SculptMode = $SculptMode
@onready var _autosave: Autosave = $Autosave
@onready var _panel: LookLabPanel = $UI/LookLabPanel
@onready var _palette: PaletteDock = $UI/PaletteDock
@onready var _sculpt_panel: SculptPanel = $UI/SculptPanel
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
	_registry.load_and_apply()

	if not _settings.has_camera_transform:
		_camera.set_start_transform(WorldIO.default_camera_transform(_terrain))

	_setup_sculpting()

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
		elif arg == "warpmouse=1":
			_warp_mouse = true
	if not _stroketest_path.is_empty():
		_run_stroke_test.call_deferred()


func _setup_sculpting() -> void:
	_brush = BrushState.new()
	_brush.size = _settings.sculpt_size
	_brush.strength = _settings.sculpt_strength
	_brush.gamma = _settings.sculpt_gamma

	_driver = TerrainEditorDriver.new()
	_driver.setup(_terrain, _brush)
	_driver.set_tool(_settings.sculpt_tool as TerrainEditorDriver.SculptTool)

	_history = StrokeHistory.new()
	_history.setup(_terrain, _settings.undo_history)

	_autosave.setup(_terrain, _settings.world_data_path, _settings.autosave_minutes)
	_cursor_ring.setup(_terrain)
	_sculpt_mode.setup(_terrain, _camera, _brush, _driver, _history, _cursor_ring)

	_history.depth_changed.connect(_sculpt_panel.set_history)
	_history.terrain_modified.connect(func() -> void:
		_autosave.mark_dirty()
		_sculpt_panel.set_dirty(true))
	_autosave.saved.connect(_on_saved)
	_sculpt_mode.tool_changed.connect(func(tool: TerrainEditorDriver.SculptTool) -> void:
		_sculpt_panel.sync_tool(tool))
	_sculpt_mode.save_requested.connect(func() -> void: _autosave.save_now(true))
	_sculpt_panel.tool_selected.connect(_sculpt_mode.select_tool)
	_sculpt_panel.size_changed.connect(func(v: float) -> void: _brush.size = v)
	_sculpt_panel.strength_changed.connect(func(v: float) -> void: _brush.strength = v)
	_sculpt_panel.gamma_changed.connect(func(v: float) -> void: _brush.gamma = v)
	_brush.changed.connect(func() -> void: _sculpt_panel.sync_brush(_brush))

	_sculpt_panel.sync_brush(_brush)
	_sculpt_panel.sync_tool(_driver.get_tool())
	_sculpt_panel.set_history(0, 0, _settings.undo_history)


func _on_saved(modified_regions: int, manual: bool) -> void:
	_sculpt_panel.set_dirty(false)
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
		# Park the cursor over terrain (below the horizon line) so cursor-ring
		# rendering can be verified in screenshots.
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
			_settings.sculpt_tool = _driver.get_tool()
			_settings.sculpt_size = _brush.size
			_settings.sculpt_strength = _brush.strength
			_settings.sculpt_gamma = _brush.gamma
		_settings.save()
	get_tree().quit()


## Scripted M1 verification (`stroketest=<report path>`): drives the real
## begin/tick/end stroke path at fixed world points, exercises undo/redo and
## save, writes measured heights to a JSON report + screenshot, then quits.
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

	sample.call("before")
	_brush.size = 60.0
	_brush.strength = 1.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.SculptTool.RAISE,
		Vector3(380, 0, 380), Vector3(420, 0, 420), 30)
	report["fps_min"] = minf(report["fps_min"], Engine.get_frames_per_second())
	sample.call("after_raise")
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.SculptTool.LOWER,
		Vector3(600, 0, 600), Vector3(640, 0, 640), 30)
	sample.call("after_lower")
	_brush.size = 120.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.SculptTool.MOUNTAIN,
		Vector3(260, 0, 720), Vector3(340, 0, 800), 40)
	report["fps_min"] = minf(report["fps_min"], Engine.get_frames_per_second())
	sample.call("after_mountain")
	_brush.size = 80.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.SculptTool.FLATTEN,
		Vector3(460, 0, 410), Vector3(540, 0, 490), 30)
	sample.call("after_strokes")

	_history.undo()
	_history.undo()
	sample.call("after_undo2")
	_history.redo()
	sample.call("after_redo")
	report["undo_depth_final"] = _history.undo_count()
	report["saved_regions"] = _autosave.save_now()

	var file := FileAccess.open(_stroketest_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(_stroketest_path + ".png")
	_shutdown()


func _on_materials_changed(defs: Array[MaterialDef]) -> void:
	_palette.rebuild(defs, _registry)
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
