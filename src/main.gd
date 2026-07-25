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
var _screenshot_path: String = ""
var _screenshot2_path: String = ""
var _frame_count: int = 0

@onready var _camera: FlyCamera = $FlyCamera
@onready var _sun: DirectionalLight3D = $Sun
@onready var _world_env: WorldEnvironment = $WorldEnv
@onready var _panel: LookLabPanel = $UI/LookLabPanel
@onready var _palette: PaletteDock = $UI/PaletteDock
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


func _process(_delta: float) -> void:
	if _screenshot_path.is_empty():
		return
	_frame_count += 1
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
	if _settings != null:
		_camera.write_state_to(_settings)
		var look: Dictionary = _panel.current_state()
		_settings.ll_nearest_filter = look["nearest"]
		_settings.ll_environment_on = look["environment"]
		_settings.ll_fog_on = look["fog"]
		_settings.ll_vertex_spacing = look["spacing"]
		_settings.save()
	get_tree().quit()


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
