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
const MODE_LAYOUT: int = 2
const MODE_PAWN: int = 3

const FKEYS: Array = [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8]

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
var _mode_before_layout: int = MODE_SCULPT
var _delete_dialog: ConfirmationDialog = null
var _pending_delete_loc: Vector2i = Vector2i.ZERO
enum NamePurpose { NEW_WORLD, IMPORT_VZ, DUPLICATE }

var _name_dialog: ConfirmationDialog = null
var _name_edit: LineEdit = null
var _name_dialog_purpose: int = NamePurpose.NEW_WORLD
var _publish_dialog: ConfirmationDialog = null
var _reset_dialog: ConfirmationDialog = null
var _void_toast_shown: bool = false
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
@onready var _layout_mode: LayoutMode = $LayoutMode
@onready var _pawn_mode: PawnMode = $PawnMode
@onready var _pawns: PawnManager = $Pawns
@onready var _pawns_root: Node3D = $PawnsRoot
@onready var _props_store: PropsStore = $PropsStore
@onready var _water_store: WaterStore = $WaterStore
@onready var _props_root: Node3D = $PropsRoot
@onready var _water_root: Node3D = $WaterRoot
@onready var _gizmo: TransformGizmo = $TransformGizmo
@onready var _autosave: Autosave = $Autosave
@onready var _mode_bar: ModeBar = $UI/ModeBar
@onready var _panel: LookLabPanel = $UI/LookLabPanel
@onready var _palette: PaletteDock = $UI/RightDock/Scroll/Column/PaletteDock
@onready var _manager: MaterialManager = $UI/RightDock/Scroll/Column/MaterialManager
@onready var _sculpt_panel: SculptPanel = $UI/SculptPanel
@onready var _material_panel: MaterialPanel = $UI/MaterialPanel
@onready var _layout_panel: LayoutPanel = $UI/LayoutPanel
@onready var _pawn_panel: PawnPanel = $UI/PawnPanel
@onready var _minimap: Minimap = $UI/Minimap
@onready var _toasts: Toasts = $UI/Toasts


var _args: Dictionary = {}


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	_settings = AppSettings.load_or_create()

	for arg: String in OS.get_cmdline_user_args():
		var eq: int = arg.find("=")
		if eq > 0:
			_args[arg.substr(0, eq)] = arg.substr(eq + 1)
		else:
			_args[arg] = ""
	# Test/CI overrides: point this boot at different dirs.
	if _args.has("worlddir"):
		_settings.world_data_path = _args["worlddir"]
	if _args.has("sandboxroot"):
		_settings.sandbox_root = _args["sandboxroot"]
	if _args.has("vzdir"):
		_settings.vz_world_path = _args["vzdir"]

	for child: Node in $UI.get_children():
		if child is Control:
			RetroTheme.apply(child)

	_sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	_sun.light_energy = 1.15
	_sun.light_color = Color("#fff0da")
	_sun.shadow_enabled = true
	_game_env = EnvironmentBuilder.build_game_env()
	_neutral_env = EnvironmentBuilder.build_neutral_env()

	_camera.apply_saved_state(_settings)
	_camera.speed_changed.connect(_mode_bar.set_camera_speed)

	var opened: WorldIO.OpenResult = WorldIO.open_or_create(
		_settings, self, _args.has("skipbootstrap"))
	if opened.terrain == null:
		_toasts.show_toast("Could not open world at %s — check settings.json" % _settings.world_data_path, true)
		_apply_look_state(_settings.ll_nearest_filter, _settings.ll_environment_on, _settings.ll_fog_on)
		return
	_terrain = opened.terrain
	_terrain.set_camera(_camera)

	_create_registry()

	if not _settings.has_camera_transform:
		_camera.set_start_transform(WorldIO.default_camera_transform(_terrain))

	_setup_editing()
	_setup_layout()
	_setup_pawns()
	_setup_navigation()
	_set_mode(_settings.active_mode)
	_registry.load_and_apply()

	_panel.init_state(
		_settings.ll_nearest_filter,
		_settings.ll_environment_on,
		_settings.ll_fog_on
	)
	_panel.nearest_toggled.connect(_on_nearest_toggled)
	_panel.environment_toggled.connect(_on_environment_toggled)
	_panel.fog_toggled.connect(_on_fog_toggled)
	_panel.visible = _settings.ll_panel_visible
	_mode_bar.sync_look_lab(_settings.ll_panel_visible)
	_minimap.visible = _settings.ui_minimap_visible
	_mode_bar.sync_map(_settings.ui_minimap_visible)
	$UI/RightDock.visible = _settings.ui_materials_visible
	_mode_bar.sync_materials(_settings.ui_materials_visible)
	_mode_bar.set_camera_speed(_camera.move_speed)
	_mode_bar.mode_selected.connect(_set_mode)
	_mode_bar.top_down_pressed.connect(_on_top_down_toggle)
	_mode_bar.look_lab_toggled.connect(func(on: bool) -> void:
		_panel.visible = on
		_settings.ll_panel_visible = on)
	_mode_bar.materials_toggled.connect(func(on: bool) -> void:
		$UI/RightDock.visible = on
		_settings.ui_materials_visible = on)
	_mode_bar.map_toggled.connect(func(on: bool) -> void:
		_minimap.visible = on
		_settings.ui_minimap_visible = on)
	_mode_bar.save_pressed.connect(func() -> void: _autosave.save_now(true))
	_mode_bar.export_pressed.connect(_start_export)
	_apply_look_state(_settings.ll_nearest_filter, _settings.ll_environment_on, _settings.ll_fog_on)
	_refresh_world_info()

	_toasts.show_toast(
		"Created world — 1 region imported" if opened.created
		else "Opened world — %d region(s)" % opened.region_count
	)

	_screenshot_path = _args.get("screenshot", "")
	_screenshot2_path = _args.get("screenshot2", "")
	_stroketest_path = _args.get("stroketest", "")
	_painttest_path = _args.get("painttest", "")
	_warp_mouse = _args.get("warpmouse", "") == "1"
	if _args.has("camlook"):
		# camlook=ex,ey,ez,tx,ty,tz — position the camera for a framed shot.
		var v: PackedFloat64Array = (_args["camlook"] as String).split_floats(",")
		if v.size() == 6:
			_camera.jump_to(Transform3D.IDENTITY
				.translated(Vector3(v[0], v[1], v[2]))
				.looking_at(Vector3(v[3], v[4], v[5]), Vector3.UP))
	if _args.has("layouttest_a"):
		_run_layout_test_a.call_deferred(_args["layouttest_a"])
	if _args.has("layouttest_b"):
		_run_layout_test_b.call_deferred(_args["layouttest_b"])
	if _args.has("layouttest_c"):
		_run_layout_test_c.call_deferred(_args["layouttest_c"])
	if _args.has("diag"):
		_run_diag.call_deferred(_args["diag"])
	if _args.has("giztest"):
		_run_giz_test.call_deferred(_args["giztest"])
	if _args.has("worldtest"):
		_run_world_test.call_deferred(_args["worldtest"])
	if _args.has("toolstest"):
		_run_tools_test.call_deferred(_args["toolstest"])
	if _args.has("brushdemo"):
		_run_brush_demo.call_deferred(_args["brushdemo"])
	if _args.has("pawntest"):
		_run_pawn_test.call_deferred(_args["pawntest"])
	if _args.has("export"):
		_run_headless_export.call_deferred(_args["export"])
	if _args.has("roundtrip_a"):
		_run_roundtrip_a.call_deferred(_args["roundtrip_a"])
	if _args.has("roundtrip_b"):
		_run_roundtrip_b.call_deferred(_args["roundtrip_b"])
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
	_autosave.backup_hook = _session_backup
	_cursor_ring.setup(_terrain)
	_sculpt_mode.setup(_terrain, _camera, _sculpt_brush, _driver, _history, _cursor_ring)
	_material_mode.setup(_terrain, _camera, _material_brush, _driver, _history,
		_cursor_ring, _registry)
	_manager.setup(_registry)

	_sculpt_mode.select_tool(_settings.sculpt_tool as TerrainEditorDriver.Tool)
	_material_mode.select_tool(_settings.mat_tool as TerrainEditorDriver.Tool)
	_material_mode.select_material(_settings.selected_material)

	_history.depth_changed.connect(_mode_bar.set_history)
	_history.terrain_modified.connect(func() -> void:
		_autosave.mark_dirty()
		_mode_bar.set_dirty(true))
	_autosave.saved.connect(_on_saved)

	_sculpt_mode.void_clicked.connect(_on_void_clicked)
	_material_mode.void_clicked.connect(_on_void_clicked)
	_sculpt_mode.notice.connect(func(text: String) -> void: _toasts.show_toast(text))
	_sculpt_mode.terrace_step = _settings.sculpt_terrace_step
	_sculpt_mode.feather_width = _settings.sculpt_feather_width
	_sculpt_panel.terrace_step_changed.connect(func(v: float) -> void:
		_sculpt_mode.terrace_step = v)
	_sculpt_panel.feather_width_changed.connect(func(v: float) -> void:
		_sculpt_mode.feather_width = v)
	_sculpt_panel.feather_pressed.connect(_sculpt_mode.apply_feather)
	_sculpt_panel.sync_tool_params(_settings.sculpt_terrace_step, _settings.sculpt_feather_width)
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
	_mode_bar.set_history(0, 0, _settings.undo_history)
	_mode_bar.set_dirty(false)


## Registry is recreated per world (fresh instance = fresh connects, no stale
## keep-last-good state ever leaking between worlds).
func _create_registry() -> void:
	_registry = MaterialsRegistry.new()
	_registry.name = "MaterialsRegistry"
	_registry.setup(_settings.world_data_path, _terrain)
	_registry.backup_hook = _session_backup
	add_child(_registry)
	_registry.materials_changed.connect(_on_materials_changed)
	_registry.load_warning.connect(func(msg: String) -> void: _toasts.show_toast(msg, true))


func _session_backup() -> void:
	BackupRotator.ensure_session_backup(_settings.world_data_path, _settings)


func _on_void_clicked() -> void:
	if _void_toast_shown:
		return
	_void_toast_shown = true
	_toasts.show_toast(
		"No region here — the map panel's '+ region at cursor' button creates one", true)


## ---- World workspaces (M5) ---------------------------------------------

func _worlds_refresh() -> void:
	_minimap.set_worlds(WorldDirs.list_worlds(_settings), _settings.world_data_path)


func _on_world_switch_requested(path: String) -> void:
	_switch_world(path)


func _on_new_world_requested() -> void:
	_name_dialog_purpose = NamePurpose.NEW_WORLD
	_name_dialog.title = "New sandbox world"
	_name_edit.text = ""
	_name_dialog.popup_centered()
	_name_edit.grab_focus()


func _on_import_vz_requested() -> void:
	_name_dialog_purpose = NamePurpose.IMPORT_VZ
	_name_dialog.title = "Import Vanzemala into a new sandbox"
	_name_edit.text = "vz-import"
	_name_dialog.popup_centered()
	_name_edit.grab_focus()


func _on_duplicate_requested() -> void:
	_name_dialog_purpose = NamePurpose.DUPLICATE
	_name_dialog.title = "Duplicate this world into a new sandbox"
	var current: String = _settings.world_data_path.get_file()
	_name_edit.text = ("vanzemala" if WorldDirs.is_same_dir(
		_settings.world_data_path, _settings.vz_world_path) else current) + "-copy"
	_name_dialog.popup_centered()
	_name_edit.grab_focus()


func _on_reset_requested() -> void:
	var on_vz: bool = WorldDirs.is_same_dir(_settings.world_data_path, _settings.vz_world_path)
	_reset_dialog.dialog_text = (
		"Reset %s?\n\nTerrain, props and water volumes are wiped back to fresh hills.\n" +
		"Your materials and textures are KEPT.\nThe current state is backed up to %s first.%s") % [
		"the PUBLISHED VANZEMALA WORLD" if on_vz else "'%s'" % _settings.world_data_path.get_file(),
		"Zemljar-worlds\\_vz_backups\\slot-1" if on_vz else ".backups\\slot-1",
		"\n\nThis is the world the game reads." if on_vz else ""]
	_reset_dialog.popup_centered()


func _on_name_dialog_confirmed() -> void:
	var world_name: String = _name_edit.text.strip_edges()
	if not WorldDirs.valid_new_name(world_name):
		_toasts.show_toast("World names: letters, digits, - and _ only (max 40)", true)
		return
	var target: String = WorldDirs.sandbox_path(_settings, world_name)
	if DirAccess.dir_exists_absolute(target):
		_toasts.show_toast("A world named '%s' already exists" % world_name, true)
		return
	match _name_dialog_purpose:
		NamePurpose.IMPORT_VZ:
			var err: Error = WorldDirs.copy_dir(
				_settings.vz_world_path, target, PackedStringArray([BackupRotator.DIR_NAME]))
			if err != OK:
				_toasts.show_toast("Import failed: %s" % error_string(err), true)
				return
			_toasts.show_toast("Imported Vanzemala into '%s'" % world_name)
		NamePurpose.DUPLICATE:
			_autosave.save_now()
			var err: Error = WorldDirs.copy_dir(
				_settings.world_data_path, target, PackedStringArray([BackupRotator.DIR_NAME]))
			if err != OK:
				_toasts.show_toast("Duplicate failed: %s" % error_string(err), true)
				return
			_toasts.show_toast("Duplicated into '%s'" % world_name)
		_:
			if DirAccess.make_dir_recursive_absolute(target) != OK:
				_toasts.show_toast("Cannot create %s" % target, true)
				return
	_switch_world(target)


func _on_publish_requested() -> void:
	if WorldDirs.is_same_dir(_settings.world_data_path, _settings.vz_world_path):
		return
	_publish_dialog.dialog_text = (
		"Replace the published Vanzemala world with this sandbox?\n\n" +
		"The current VZ world is backed up to Zemljar-worlds\\_vz_backups\\slot-1 first.\n" +
		"The game and exporter will see the new world immediately.")
	_publish_dialog.popup_centered()


func _on_publish_confirmed() -> void:
	if WorldDirs.is_same_dir(_settings.world_data_path, _settings.vz_world_path):
		return
	_autosave.save_now()
	var err: Error = BackupRotator.backup_vz(_settings)
	if err != OK:
		_toasts.show_toast("Publish aborted — VZ backup failed (%s), nothing changed" % error_string(err), true)
		return
	var vz: String = _settings.vz_world_path
	var old: String = vz + ".publish-old"
	# Rename-first doubles as a Windows lock test: if anything holds the VZ dir
	# (Godot editor open on vz-godot), we abort before touching a byte.
	err = DirAccess.rename_absolute(vz, old)
	if err != OK:
		_toasts.show_toast("Publish aborted — VZ is locked (Godot editor open on vz-godot?), nothing changed", true)
		return
	err = WorldDirs.copy_dir(_settings.world_data_path, vz,
		PackedStringArray([BackupRotator.DIR_NAME]))
	if err != OK:
		_toasts.show_toast(
			"Publish FAILED mid-copy (%s) — intact VZ preserved at %s and in _vz_backups\\slot-1" % [
				error_string(err), old], true)
		return
	WorldDirs.remove_dir_recursive(old)
	_toasts.show_toast("Published to Vanzemala — previous VZ in _vz_backups\\slot-1")


## World switch: fully synchronous — NO await may ever be added here or in the
## helpers below (modes' _process must never observe a freed terrain mid-flow).
func _switch_world(target: String) -> void:
	if WorldDirs.is_same_dir(target, _settings.world_data_path):
		return
	var old_path: String = _settings.world_data_path
	_close_world(true)
	_settings.world_data_path = target
	if not _args.has("worlddir"):
		_settings.save()
	if not _open_current_world():
		_toasts.show_toast("Could not open %s — returning to previous world" % target, true)
		_settings.world_data_path = old_path
		if not _args.has("worlddir"):
			_settings.save()
		if not _open_current_world():
			_toasts.show_toast("Previous world also failed to open — check settings.json", true)


## Teardown half: quiesce, optionally save, free everything world-bound.
func _close_world(save_outgoing: bool) -> void:
	_sculpt_mode.set_active(false)
	_material_mode.set_active(false)
	_layout_mode.set_active(false)
	_pawn_mode.set_active(false)
	if save_outgoing:
		_autosave.save_now()
	_settings.set_world_camera(_settings.world_data_path, _camera.persistable_transform())
	_pawn_mode.clear_all()
	_props_store.unload()
	_water_store.unload()
	remove_child(_registry)
	_registry.free()
	_registry = null
	_history.reset(null)
	remove_child(_terrain)
	_terrain.free()
	_terrain = null


## Reopen half: open settings.world_data_path and re-point every consumer.
func _open_current_world() -> bool:
	var opened: WorldIO.OpenResult = WorldIO.open_or_create(_settings, self, false)
	if opened.terrain == null:
		return false
	_terrain = opened.terrain
	_terrain.set_camera(_camera)
	_create_registry()
	_manager.setup(_registry)

	_driver.retarget(_terrain)
	_history.reset(_terrain)
	_autosave.retarget(_terrain, _settings.world_data_path)
	_cursor_ring.setup(_terrain)
	_sculpt_mode.retarget(_terrain)
	_material_mode.retarget(_terrain, _registry)
	_layout_mode.retarget(_terrain)
	_pawn_mode.retarget(_terrain)
	_pawns.retarget(_terrain)
	_minimap.setup(_terrain, _camera)

	_props_store.load_props(_settings.world_data_path, _props_root)
	_water_store.load_water(_settings.world_data_path, _water_root)

	_set_mode(_mode)
	_registry.load_and_apply()

	var saved_cam: Variant = _settings.get_world_camera(_settings.world_data_path)
	if saved_cam != null:
		_camera.jump_to(saved_cam)
	else:
		_camera.jump_to(WorldIO.default_camera_transform(_terrain))

	var look: Dictionary = _panel.current_state()
	_apply_look_state(look["nearest"], look["environment"], look["fog"])
	_refresh_world_info()
	_mode_bar.set_dirty(false)
	_worlds_refresh()
	_toasts.show_toast("Switched to %s — %d region(s)" % [
		_settings.world_data_path.get_file(), opened.region_count])
	return true


## Reset (M5, Alex-requested): nuke the ACTIVE world's terrain/props/water back
## to fresh seed hills. The materials library (materials.json + textures/)
## survives; a backup slot is rotated unconditionally first.
func _reset_world_confirmed() -> void:
	var world_dir: String = _settings.world_data_path
	var backups_root: String
	if WorldDirs.is_same_dir(world_dir, _settings.vz_world_path):
		backups_root = _settings.sandbox_root.path_join(WorldDirs.VZ_BACKUPS_DIR)
	else:
		backups_root = world_dir.path_join(BackupRotator.DIR_NAME)
	var err: Error = BackupRotator.rotate_into(backups_root, world_dir)
	if err != OK:
		_toasts.show_toast("Reset aborted — backup failed (%s), nothing changed" % error_string(err), true)
		return
	_close_world(false)
	var dir := DirAccess.open(world_dir)
	if dir != null:
		for file_name: String in dir.get_files():
			if file_name.begins_with("terrain3d") and file_name.ends_with(".res"):
				DirAccess.remove_absolute(world_dir.path_join(file_name))
			elif file_name == "props.json" or file_name == "water.json":
				DirAccess.remove_absolute(world_dir.path_join(file_name))
	_settings.world_cameras.erase(WorldDirs.normalize(world_dir))
	if not _open_current_world():
		_toasts.show_toast("Reset failed to reopen the world — check settings.json", true)
		return
	_toasts.show_toast("World reset — fresh terrain; previous state in %s\\slot-1" % (
		"_vz_backups" if WorldDirs.is_same_dir(world_dir, _settings.vz_world_path)
		else ".backups"))


func _setup_layout() -> void:
	_props_store.store_warning.connect(func(msg: String) -> void: _toasts.show_toast(msg, true))
	_water_store.store_warning.connect(func(msg: String) -> void: _toasts.show_toast(msg, true))
	_props_store.backup_hook = _session_backup
	_water_store.backup_hook = _session_backup
	_props_store.load_props(_settings.world_data_path, _props_root)
	_water_store.load_water(_settings.world_data_path, _water_root)
	_layout_mode.setup(_terrain, _camera, _cursor_ring, _props_store, _water_store, _gizmo)
	_layout_mode.void_clicked.connect(_on_void_clicked)
	_layout_mode.kind_changed.connect(_layout_panel.sync_kind)
	_layout_mode.selection_changed.connect(_refresh_layout_selection)
	_layout_panel.kind_selected.connect(_layout_mode.select_kind)
	_layout_panel.water_size_changed.connect(func(size: Vector2) -> void:
		if _layout_mode.selection_kind() == LayoutMode.SelKind.WATER:
			_water_store.set_size(_layout_mode.selection_index(), size))
	_layout_panel.water_surface_changed.connect(func(y: float) -> void:
		if _layout_mode.selection_kind() == LayoutMode.SelKind.WATER:
			_water_store.set_surface_y(_layout_mode.selection_index(), y))
	_layout_panel.prop_position_changed.connect(func(pos: Vector3) -> void:
		if _layout_mode.selection_kind() == LayoutMode.SelKind.PROP:
			_props_store.set_position(_layout_mode.selection_index(), pos)
			_layout_mode.sync_gizmo_to_selection())
	_layout_panel.sync_kind(_layout_mode.get_kind())
	if _props_store.count() > 0 or _water_store.count() > 0:
		_toasts.show_toast("Layout: %d prop(s), %d water volume(s)" % [
			_props_store.count(), _water_store.count()])


func _refresh_layout_selection() -> void:
	match _layout_mode.selection_kind():
		LayoutMode.SelKind.PROP:
			_layout_panel.show_prop_selection(
				_props_store.get_prop(_layout_mode.selection_index()),
				_layout_mode.selection_index(), _layout_mode.gizmo_hint())
		LayoutMode.SelKind.WATER:
			_layout_panel.show_water_selection(
				_water_store.get_volume(_layout_mode.selection_index()),
				_layout_mode.selection_index(), _layout_mode.gizmo_hint())
		_:
			_layout_panel.show_selection_none()


func _setup_pawns() -> void:
	_pawns.setup(_terrain, _pawns_root)
	_pawn_mode.setup(_terrain, _camera, _cursor_ring, _pawns)
	_pawn_mode.tool_changed.connect(_pawn_panel.sync_tool)
	_pawn_mode.status_changed.connect(_pawn_panel.set_status)
	_pawn_mode.void_clicked.connect(_on_void_clicked)
	_pawn_panel.tool_selected.connect(_pawn_mode.select_tool)
	_pawn_panel.run_default_toggled.connect(_pawn_mode.set_run_default)
	_pawn_panel.follow_toggled.connect(_pawn_mode.set_follow)
	_pawn_panel.clear_all_pressed.connect(_pawn_mode.clear_all)
	_pawn_panel.sync_tool(_pawn_mode.get_tool())


func _setup_navigation() -> void:
	_minimap.setup(_terrain, _camera)
	_minimap.jump_requested.connect(_on_minimap_jump)
	_minimap.create_region_requested.connect(_on_create_region)
	_minimap.delete_region_requested.connect(_on_delete_region)
	_minimap.world_switch_requested.connect(_on_world_switch_requested)
	_minimap.new_world_requested.connect(_on_new_world_requested)
	_minimap.import_vz_requested.connect(_on_import_vz_requested)
	_minimap.publish_requested.connect(_on_publish_requested)
	_minimap.duplicate_world_requested.connect(_on_duplicate_requested)
	_minimap.reset_world_requested.connect(_on_reset_requested)
	_delete_dialog = ConfirmationDialog.new()
	_delete_dialog.title = "Delete region"
	_delete_dialog.ok_button_text = "Delete"
	_delete_dialog.confirmed.connect(_on_delete_region_confirmed)
	add_child(_delete_dialog)
	_name_dialog = ConfirmationDialog.new()
	_name_dialog.ok_button_text = "Create"
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "world name (letters, digits, - _)"
	_name_edit.custom_minimum_size = Vector2(260, 0)
	_name_edit.text_submitted.connect(func(_t: String) -> void:
		_name_dialog.hide()
		_on_name_dialog_confirmed())
	_name_dialog.add_child(_name_edit)
	_name_dialog.register_text_enter(_name_edit)
	_name_dialog.confirmed.connect(_on_name_dialog_confirmed)
	add_child(_name_dialog)
	_publish_dialog = ConfirmationDialog.new()
	_publish_dialog.title = "Publish to Vanzemala"
	_publish_dialog.ok_button_text = "Publish"
	_publish_dialog.confirmed.connect(_on_publish_confirmed)
	add_child(_publish_dialog)
	_reset_dialog = ConfirmationDialog.new()
	_reset_dialog.title = "Reset world"
	_reset_dialog.ok_button_text = "Reset"
	_reset_dialog.confirmed.connect(_reset_world_confirmed)
	add_child(_reset_dialog)
	_worlds_refresh()


func _on_minimap_jump(target: Vector3) -> void:
	if _camera.is_top_down():
		_camera.global_position = Vector3(target.x, _camera.global_position.y, target.z)
	else:
		var ground: float = _terrain.data.get_height(target)
		if is_nan(ground):
			ground = 0.0
		var y: float = maxf(_camera.global_position.y, ground + 60.0)
		_camera.global_position = Vector3(target.x, y, target.z)
	_pawn_mode.notify_camera_teleport()
	_toasts.show_toast("Jumped to region (%d, %d)" % [
		floori(target.x / _region_span()), floori(target.z / _region_span())])


func _region_span() -> float:
	return float(_terrain.region_size) * _terrain.vertex_spacing


## Cursor position for region ops: terrain hit, or the sea-level plane when
## aiming at the void (there is no terrain to hit where no region exists yet).
func _cursor_world_pos() -> Variant:
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = _camera.project_ray_origin(mouse)
	var dir: Vector3 = _camera.project_ray_normal(mouse)
	var hit: Vector3 = _terrain.get_intersection(origin, dir, false)
	if is_finite(hit.x) and absf(hit.x) < 3.0e38:
		return hit
	if absf(dir.y) > 0.0001:
		var t: float = -origin.y / dir.y
		if t > 0.0:
			return origin + dir * t
	return null


func _on_create_region() -> void:
	var pos: Variant = _cursor_world_pos()
	if pos == null:
		_toasts.show_toast("Aim the cursor where the region should go", true)
		return
	var loc := Vector2i(
		floori((pos as Vector3).x / _region_span()),
		floori((pos as Vector3).z / _region_span()))
	if _terrain.data.has_region(loc):
		_toasts.show_toast("Region (%d, %d) already exists" % [loc.x, loc.y])
		return
	_session_backup()
	_terrain.data.add_region_blank(loc, true)
	_terrain.data.save_directory(_settings.world_data_path)
	_refresh_world_info()
	_toasts.show_toast("Created region (%d, %d)" % [loc.x, loc.y])


func _on_delete_region() -> void:
	var pos: Variant = _cursor_world_pos()
	if pos == null:
		_toasts.show_toast("Aim the cursor at the region to delete", true)
		return
	var loc := Vector2i(
		floori((pos as Vector3).x / _region_span()),
		floori((pos as Vector3).z / _region_span()))
	if not _terrain.data.has_region(loc):
		_toasts.show_toast("No region at (%d, %d)" % [loc.x, loc.y])
		return
	_pending_delete_loc = loc
	_delete_dialog.dialog_text = (
		"Delete region (%d, %d) and all its terrain data?\nThis cannot be undone." % [loc.x, loc.y])
	_delete_dialog.popup_centered()


func _on_delete_region_confirmed() -> void:
	if not _terrain.data.has_region(_pending_delete_loc):
		return
	_session_backup()
	_terrain.data.remove_region(_terrain.data.get_region(_pending_delete_loc), true)
	_terrain.data.save_directory(_settings.world_data_path)
	_refresh_world_info()
	_toasts.show_toast("Deleted region (%d, %d)" % [_pending_delete_loc.x, _pending_delete_loc.y])


func _set_mode(mode: int) -> void:
	if mode == MODE_LAYOUT and _mode != MODE_LAYOUT:
		_mode_before_layout = _mode
	_mode = mode
	_sculpt_mode.set_active(mode == MODE_SCULPT)
	_material_mode.set_active(mode == MODE_MATERIAL)
	_layout_mode.set_active(mode == MODE_LAYOUT)
	_pawn_mode.set_active(mode == MODE_PAWN)
	_sculpt_panel.visible = mode == MODE_SCULPT
	_material_panel.visible = mode == MODE_MATERIAL
	_layout_panel.visible = mode == MODE_LAYOUT
	_pawn_panel.visible = mode == MODE_PAWN
	# The materials dock is toggleable from the bar in any mode, and entering
	# Paint mode always brings it up — painting without the palette is useless.
	if mode == MODE_MATERIAL and _settings != null and not _settings.ui_materials_visible:
		_settings.ui_materials_visible = true
	if _settings != null:
		$UI/RightDock.visible = _settings.ui_materials_visible
		_mode_bar.sync_materials(_settings.ui_materials_visible)
	_mode_bar.sync_mode(mode)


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
	if _camera.is_flying() or _driver.is_stroking():
		return
	match key.physical_keycode:
		KEY_TAB:
			# Frozen semantics: Sculpt <-> Material. From Layout, Tab lands in Sculpt.
			_set_mode(MODE_MATERIAL if _mode == MODE_SCULPT else MODE_SCULPT)
			get_viewport().set_input_as_handled()
		KEY_P:
			_set_mode(_mode_before_layout if _mode == MODE_LAYOUT else MODE_LAYOUT)
			get_viewport().set_input_as_handled()
		KEY_O:
			_on_top_down_toggle()
			get_viewport().set_input_as_handled()
		_:
			var slot: int = FKEYS.find(key.physical_keycode)
			if slot < 0:
				return
			if key.shift_pressed:
				_settings.set_bookmark(slot, _camera.persistable_transform())
				_camera.write_state_to(_settings)
				_settings.save()
				_toasts.show_toast("Bookmark %d set" % (slot + 1))
			elif _settings.has_bookmark(slot):
				_camera.jump_to(_settings.get_bookmark(slot))
				_pawn_mode.notify_camera_teleport()
				_toasts.show_toast("Bookmark %d" % (slot + 1))
			else:
				_toasts.show_toast("Bookmark %d is empty — Shift+F%d sets it" % [slot + 1, slot + 1])
			get_viewport().set_input_as_handled()


func _on_material_selected(id: int) -> void:
	_palette.set_selection(id)
	_manager.show_material(_registry.get_def(id))
	_driver.set_selected_material(id)


func _on_tint_color_changed(color: Color) -> void:
	_driver.set_tint_color(color)


func _on_top_down_toggle() -> void:
	_camera.toggle_top_down()
	_mode_bar.sync_top_down(_camera.is_top_down())
	_toasts.show_toast(
		"Top-down view — wheel zooms, WASD pans, O returns"
		if _camera.is_top_down() else "Perspective view restored")


func _on_saved(modified_regions: int, manual: bool) -> void:
	_mode_bar.set_dirty(false)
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
	# A worlddir-override boot is a test/CI context: it must never persist its
	# temporary world path (or anything else) into the user's settings.json.
	if _args.has("worlddir"):
		get_tree().quit()
		return
	if _settings != null:
		_camera.write_state_to(_settings)
		_settings.set_world_camera(_settings.world_data_path, _camera.persistable_transform())
		var look: Dictionary = _panel.current_state()
		_settings.ll_nearest_filter = look["nearest"]
		_settings.ll_environment_on = look["environment"]
		_settings.ll_fog_on = look["fog"]
		_settings.ll_panel_visible = _panel.visible
		if _driver != null:
			_settings.active_mode = _mode
			_settings.sculpt_tool = _sculpt_mode.get_tool()
			_settings.sculpt_size = _sculpt_brush.size
			_settings.sculpt_strength = _sculpt_brush.strength
			_settings.sculpt_gamma = _sculpt_brush.gamma
			_settings.sculpt_terrace_step = _sculpt_mode.terrace_step
			_settings.sculpt_feather_width = _sculpt_mode.feather_width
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


## Layout test phase A: place props/water, set+jump bookmarks, create a
## throwaway region; save everything and quit. Phase B (fresh boot) verifies
## persistence, then deletes one prop and the region. Phase C (fresh boot)
## verifies the deletions stuck on disk.
func _run_layout_test_a(report_path: String) -> void:
	for i: int in 30:
		await get_tree().process_frame
	var report: Dictionary = {}
	_set_mode(MODE_LAYOUT)

	var here: Transform3D = _camera.global_transform
	_settings.set_bookmark(0, here)
	_camera.global_position += Vector3(200, 40, 150)
	_settings.set_bookmark(1, _camera.global_transform)
	_settings.save()
	_camera.jump_to(_settings.get_bookmark(0))
	report["bookmark_jump_ok"] = _camera.global_position.distance_to(here.origin) < 0.01

	var valley := Vector3(440, 0, 440)
	for i: int in 3:
		var at := valley + Vector3(i * 12.0, 0, i * 6.0)
		at.y = _terrain.data.get_height(at)
		_props_store.add_prop("hut", at, 0.0, 1.0)
	var person := valley + Vector3(-8, 0, 4)
	person.y = _terrain.data.get_height(person)
	_props_store.add_prop("dummy_person", person, 0.0, 1.0)
	_props_store.set_rotation(1, deg_to_rad(45.0))
	report["props_placed"] = _props_store.count()

	var lake_at := Vector3(400, 0, 400)
	var lake_ground: float = _terrain.data.get_height(lake_at)
	var water_index: int = _water_store.add_volume(
		Vector2(lake_at.x, lake_at.z), lake_ground + 2.0)
	_water_store.set_size(water_index, Vector2(90, 70))
	report["water_placed"] = _water_store.count()
	report["water_surface"] = _water_store.get_volume(water_index)["surface_y"]

	_terrain.data.add_region_blank(Vector2i(2, 2), true)
	_terrain.data.save_directory(_settings.world_data_path)
	report["region_2_2_created"] = _terrain.data.has_region(Vector2i(2, 2))
	_refresh_world_info()
	_write_report(report_path, report)
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(report_path + ".png")
	_shutdown()


func _run_layout_test_b(report_path: String) -> void:
	for i: int in 30:
		await get_tree().process_frame
	var report: Dictionary = {}
	report["props_after_relaunch"] = _props_store.count()
	report["hut1_rotation_deg"] = rad_to_deg((_props_store.get_prop(1).get("rotation", Vector3.ZERO) as Vector3).y)
	report["water_after_relaunch"] = _water_store.count()
	report["water_surface"] = _water_store.get_volume(0).get("surface_y", -9999.0)
	report["water_size"] = str(_water_store.get_volume(0).get("size", Vector2.ZERO))
	report["region_2_2_present"] = _terrain.data.has_region(Vector2i(2, 2))
	report["bookmark0_present"] = _settings.has_bookmark(0)
	report["bookmark1_present"] = _settings.has_bookmark(1)

	_props_store.remove_prop(3)  # the person
	report["props_after_delete"] = _props_store.count()
	if _terrain.data.has_region(Vector2i(2, 2)):
		_terrain.data.remove_region(_terrain.data.get_region(Vector2i(2, 2)), true)
		_terrain.data.save_directory(_settings.world_data_path)
	report["region_2_2_after_delete"] = _terrain.data.has_region(Vector2i(2, 2))
	_write_report(report_path, report)
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(report_path + ".png")
	_shutdown()


func _run_layout_test_c(report_path: String) -> void:
	for i: int in 10:
		await get_tree().process_frame
	_write_report(report_path, {
		"props_final": _props_store.count(),
		"water_final": _water_store.count(),
		"region_2_2_resurrected": _terrain.data.has_region(Vector2i(2, 2)),
	})
	_shutdown()


## Gizmo apply-path test: select a prop and a water volume, push translate/
## rotate/size deltas through the real gizmo handlers, verify data + disk.
func _run_giz_test(report_path: String) -> void:
	for i: int in 40:
		await get_tree().process_frame
	var report: Dictionary = {}
	_set_mode(MODE_LAYOUT)

	_layout_mode.debug_select(LayoutMode.SelKind.PROP, 0)
	var before: Vector3 = _props_store.get_prop(0)["position"]
	_layout_mode.debug_apply_translate(Vector3.RIGHT, 5.0)
	_layout_mode.debug_apply_translate(Vector3.UP, 2.0)
	var after: Vector3 = _props_store.get_prop(0)["position"]
	report["prop_moved_ok"] = (after - before).is_equal_approx(Vector3(5, 2, 0))
	_layout_mode.debug_apply_rotate(Vector3.RIGHT, deg_to_rad(30.0))
	report["prop_pitch_deg"] = rad_to_deg((_props_store.get_prop(0)["rotation"] as Vector3).x)

	_layout_mode.debug_select(LayoutMode.SelKind.WATER, 0)
	var wsize_before: Vector2 = _water_store.get_volume(0)["size"]
	_layout_mode.debug_apply_size(Vector3.RIGHT, 10.0)
	var wsize_after: Vector2 = _water_store.get_volume(0)["size"]
	report["water_sized_ok"] = is_equal_approx(wsize_after.x, wsize_before.x + 20.0)
	var wy_before: float = _water_store.get_volume(0)["surface_y"]
	_layout_mode.debug_apply_translate(Vector3.UP, 1.5)
	report["water_surface_ok"] = is_equal_approx(
		float(_water_store.get_volume(0)["surface_y"]), wy_before + 1.5)

	# Disk proof: the sidecars were rewritten by the drag-end saves.
	var props_disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		_settings.world_data_path.path_join("props.json")))
	var p0: Dictionary = props_disk["props"][0]
	report["disk_rotation_len"] = (p0.get("rotation", []) as Array).size()
	report["disk_pos_x"] = float((p0["position"] as Array)[0])

	# Leave the prop selected with the MOVE gizmo showing for the screenshot.
	_layout_mode.debug_select(LayoutMode.SelKind.PROP, 0)
	_write_report(report_path, report)
	for i: int in 10:
		await get_tree().process_frame
	_save_screenshot(report_path + ".png")
	_shutdown()


## Export button (M4): chunked so the UI stays alive; progress in the bar.
func _start_export() -> void:
	_toasts.show_toast("Exporting bundle…")
	var report: Dictionary = await _export_now()
	_refresh_world_info()
	if report["ok"]:
		_toasts.show_toast("Exported %dx%d to %s" % [
			(report["size_px"] as Vector2i).x, (report["size_px"] as Vector2i).y,
			_settings.export_path])
	else:
		_toasts.show_toast("Export failed: %s" % report["error"], true)


func _export_now() -> Dictionary:
	var exporter := WorldExporter.new()
	exporter.progress.connect(func(f: float) -> void:
		_mode_bar.set_world_info("exporting %d%%" % roundi(f * 100.0)))
	return await exporter.export_bundle(
		_terrain, _settings.world_data_path, _settings.export_path,
		_water_store.to_manifest_array())


func _run_headless_export(export_dir: String) -> void:
	for i: int in 10:
		await get_tree().process_frame
	if not export_dir.is_empty():
		_settings.export_path = export_dir
	var report: Dictionary = await _export_now()
	print("ZEMLJAR EXPORT %s" % JSON.stringify(report))
	get_tree().quit(0 if report["ok"] else 1)


## Round-trip phase A: export the live world, record sampled heights and
## material IDs, and self-check material_id.png against the live getters.
func _run_roundtrip_a(report_path: String) -> void:
	for i: int in 20:
		await get_tree().process_frame
	var report: Dictionary = {"export": await _export_now()}
	if not report["export"]["ok"]:
		_write_report(report_path, report)
		_shutdown()
		return
	var origin: Vector2 = report["export"]["origin_world"]
	var size_px: Vector2i = report["export"]["size_px"]
	report["export"]["size_px"] = [size_px.x, size_px.y]
	report["export"]["origin_world"] = [origin.x, origin.y]

	var rng := RandomNumberGenerator.new()
	rng.seed = 71394
	var samples: Array = []
	var id_img: Image = Image.new()
	id_img.load_png_from_buffer(FileAccess.get_file_as_bytes(
		_settings.export_path.path_join("material_id.png")))
	var png_mismatches: int = 0
	for i: int in 200:
		var px := Vector2i(rng.randi_range(0, size_px.x - 1), rng.randi_range(0, size_px.y - 1))
		var gpos := Vector3(
			origin.x + (float(px.x) + 0.5) * WorldIO.VERTEX_SPACING, 0.0,
			origin.y + (float(px.y) + 0.5) * WorldIO.VERTEX_SPACING)
		var h: float = _terrain.data.get_height(gpos)
		samples.append([px.x, px.y, h if is_finite(h) else -99999.0])
		var live_id: int = WorldExporter.VOID_ID
		var base: int = _terrain.data.get_control_base_id(gpos)
		if base >= 0 and base <= MaterialDef.MAX_ID:
			live_id = (_terrain.data.get_control_overlay_id(gpos)
				if _terrain.data.get_control_blend(gpos) >= 0.5 else base)
		if id_img.get_pixel(px.x, px.y).r8 != live_id:
			png_mismatches += 1
	report["samples"] = samples
	report["png_id_mismatches"] = png_mismatches
	_write_report(report_path, report)
	_shutdown()


## Round-trip phase B (fresh temp world via worlddir/skipbootstrap): import
## the bundle's EXR at the manifest origin, compare against phase A samples.
func _run_roundtrip_b(report_path: String) -> void:
	for i: int in 20:
		await get_tree().process_frame
	var report: Dictionary = {}
	var bundle_dir: String = _args.get("bundle", _settings.export_path)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		bundle_dir.path_join("world_manifest.json")))
	var origin_arr: Array = manifest["export_rect"]["origin_world"]
	var height_img: Image = Image.new()
	height_img.load_exr_from_buffer(FileAccess.get_file_as_bytes(
		bundle_dir.path_join("height.exr")))
	_terrain.data.import_images([height_img, null, null],
		Vector3(origin_arr[0], 0.0, origin_arr[1]), 0.0, 1.0)

	var phase_a: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		_args.get("reporta", "")))
	var max_diff: float = 0.0
	var compared: int = 0
	for s: Variant in (phase_a["samples"] as Array):
		var expected: float = s[2]
		if expected <= -99998.0:
			continue
		var gpos := Vector3(
			float(origin_arr[0]) + (float(s[0]) + 0.5) * WorldIO.VERTEX_SPACING, 0.0,
			float(origin_arr[1]) + (float(s[1]) + 0.5) * WorldIO.VERTEX_SPACING)
		var h: float = _terrain.data.get_height(gpos)
		if is_finite(h):
			max_diff = maxf(max_diff, absf(h - expected))
			compared += 1
	report["compared"] = compared
	report["max_height_diff"] = max_diff
	report["pass"] = compared > 100 and max_diff < 0.001
	_write_report(report_path, report)
	_shutdown()


## M5 pawn verification: spawn, measure gait speeds, follow-cam drift,
## off-region walking, dolly, removal.
func _run_pawn_test(report_path: String) -> void:
	for i: int in 30:
		await get_tree().process_frame
	var report: Dictionary = {}
	_set_mode(MODE_PAWN)

	var spots: Array = [Vector3(400, 0, 400), Vector3(430, 0, 400), Vector3(400, 0, 430)]
	for s: Vector3 in spots:
		_pawn_mode.debug_spawn(s)
	report["spawned"] = _pawns.count()
	var p0: Vector3 = _pawns.get_pawn_position(0)
	var ground: float = _terrain.data.get_height(p0)
	report["spawn_y_matches_ground"] = absf(p0.y - ground) < 0.01

	# Walk speed: order pawn 0 +40 m east, integrate over ~1.5 s.
	_pawns.select(0)
	_pawn_mode.debug_order(0, p0 + Vector3(40, 0, 0), false)
	var start: Vector3 = _pawns.get_pawn_position(0)
	var elapsed: float = 0.0
	for i: int in 90:
		var dt: float = get_process_delta_time()
		elapsed += dt
		await get_tree().process_frame
	var walked: float = Vector2(
		_pawns.get_pawn_position(0).x - start.x,
		_pawns.get_pawn_position(0).z - start.z).length()
	report["walk_speed"] = walked / elapsed

	# Run speed on pawn 1.
	_pawns.select(1)
	var p1: Vector3 = _pawns.get_pawn_position(1)
	_pawn_mode.debug_order(1, p1 + Vector3(0, 0, 120), true)
	start = _pawns.get_pawn_position(1)
	elapsed = 0.0
	for i: int in 90:
		elapsed += get_process_delta_time()
		await get_tree().process_frame
	walked = Vector2(
		_pawns.get_pawn_position(1).x - start.x,
		_pawns.get_pawn_position(1).z - start.z).length()
	report["run_speed"] = walked / elapsed

	# Follow-cam drift while pawn 1 keeps running.
	_pawn_mode.set_follow(true)
	var offset0: Vector3 = _camera.global_position - _pawns.get_pawn_position(1)
	var max_drift: float = 0.0
	for i: int in 30:
		await get_tree().process_frame
		var offset: Vector3 = _camera.global_position - _pawns.get_pawn_position(1)
		max_drift = maxf(max_drift, (offset - offset0).length())
	report["follow_drift"] = max_drift
	_pawn_mode.set_follow(false)

	# Off-region walk: order pawn 2 far outside any region; y must hold steady.
	var p2: Vector3 = _pawns.get_pawn_position(2)
	_pawns.select(2)
	_pawn_mode.debug_order(2, Vector3(-500, 0, -500), true)
	for i: int in 60:
		await get_tree().process_frame
	report["offregion_y_finite"] = is_finite(_pawns.get_pawn_position(2).y)

	var cam_before: Vector3 = _camera.global_position
	_camera.dolly(3.0, false)
	report["dolly_moved"] = cam_before.distance_to(_camera.global_position) > 1.0

	_pawns.remove(0)
	report["after_remove"] = _pawns.count()
	_pawn_mode.clear_all()
	report["after_clear"] = _pawns.count()
	_write_report(report_path, report)
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(report_path + ".png")
	_shutdown()


## M5 workspace verification. Boot with worlddir=<tmp>/world_a,
## sandboxroot=<tmp>/sboxes, vzdir=<tmp>/fake_vz (marker file pre-seeded).
func _run_world_test(report_path: String) -> void:
	for i: int in 30:
		await get_tree().process_frame
	var report: Dictionary = {}
	var world_a: String = _settings.world_data_path
	# debug_stroke drives the active mode's pipeline — like every stroke test,
	# run in Sculpt mode regardless of the user's persisted boot mode.
	_set_mode(MODE_SCULPT)

	_props_store.add_prop("hut", Vector3(400, 0, 400), 0.0, 1.0)
	var probe := Vector3(500, 0, 500)
	var height_a: float = _terrain.data.get_height(probe)
	report["a_props"] = _props_store.count()

	# Bisect diagnostics: strokes must bite (a) at boot, (b) after switches.
	_sculpt_brush.size = 40.0
	_sculpt_brush.strength = 1.0
	var h0: float = _terrain.data.get_height(Vector3(700, 0, 700))
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(700, 0, 700), Vector3(700, 0, 700), 10)
	report["dbg_boot_stroke_delta"] = _terrain.data.get_height(Vector3(700, 0, 700)) - h0
	_history.undo()

	# New sandbox B.
	var path_b: String = WorldDirs.sandbox_path(_settings, "wt_b")
	DirAccess.make_dir_recursive_absolute(path_b)
	_switch_world(path_b)
	report["b_active"] = WorldDirs.is_same_dir(_settings.world_data_path, path_b)
	report["b_props_isolated"] = _props_store.count() == 0
	report["b_regions"] = _terrain.data.get_region_count()
	report["b_palette_loaded"] = _registry.get_defs().size() > 0
	report["b_undo_reset"] = _history.undo_count() == 0

	# First save in B triggers exactly one backup slot; second save adds none.
	_sculpt_brush.size = 40.0
	_sculpt_brush.strength = 1.0
	var hb: float = _terrain.data.get_height(Vector3(410, 0, 410))
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(400, 0, 400), Vector3(420, 0, 420), 10)
	report["dbg_b_stroke_delta"] = _terrain.data.get_height(Vector3(410, 0, 410)) - hb
	# Direct driver stroke (bypasses SculptMode) — splits the suspect layers.
	var hd: float = _terrain.data.get_height(Vector3(600, 0, 600))
	_driver.set_tool(TerrainEditorDriver.Tool.RAISE)
	_driver.begin_stroke(Vector3(600, 0, 600), 0.0)
	for i: int in 15:
		await get_tree().process_frame
		_driver.stroke_to(Vector3(600, 0, 600), 0.0)
	_driver.end_stroke()
	report["dbg_b_direct_delta"] = _terrain.data.get_height(Vector3(600, 0, 600)) - hd
	report["dbg_mode"] = _mode
	_autosave.save_now(true)
	var slot1: String = path_b.path_join(".backups/slot-1")
	report["b_backup_slot1"] = DirAccess.dir_exists_absolute(slot1)
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(430, 0, 430), Vector3(440, 0, 440), 10)
	_autosave.save_now(true)
	report["b_backup_slot2_absent"] = not DirAccess.dir_exists_absolute(
		path_b.path_join(".backups/slot-2"))
	_terrain.data.add_region_blank(Vector2i(1, 0), true)
	_terrain.data.save_directory(_settings.world_data_path)

	# Back to A: everything must be exactly as left.
	_switch_world(world_a)
	report["a_props_back"] = _props_store.count()
	report["a_height_stable"] = absf(_terrain.data.get_height(probe) - height_a) < 0.001
	report["a_no_b_region"] = not _terrain.data.has_region(Vector2i(1, 0))

	# Import VZ (fake dir with marker) into a sandbox.
	_name_dialog_purpose = NamePurpose.IMPORT_VZ
	_name_edit.text = "wt_import"
	_on_name_dialog_confirmed()
	report["import_active"] = _settings.world_data_path.get_file() == "wt_import"
	report["import_has_marker"] = FileAccess.file_exists(
		_settings.world_data_path.path_join("vz_marker.txt"))

	# Publish the import back over fake VZ.
	FileAccess.open(_settings.world_data_path.path_join("sandbox_marker.txt"),
		FileAccess.WRITE).store_string("from sandbox")
	_on_publish_confirmed()
	report["publish_marker_arrived"] = FileAccess.file_exists(
		_settings.vz_world_path.path_join("sandbox_marker.txt"))
	report["publish_backup_kept_old"] = FileAccess.file_exists(
		_settings.sandbox_root.path_join("_vz_backups/slot-1/vz_marker.txt"))
	report["publish_no_residue"] = not DirAccess.dir_exists_absolute(
		_settings.vz_world_path + ".publish-old")

	# Duplicate the active sandbox, then reset the copy.
	_name_dialog_purpose = NamePurpose.DUPLICATE
	_name_edit.text = "wt_dup"
	_on_name_dialog_confirmed()
	report["dup_active"] = _settings.world_data_path.get_file() == "wt_dup"
	report["dup_has_marker"] = FileAccess.file_exists(
		_settings.world_data_path.path_join("vz_marker.txt"))

	_props_store.add_prop("hut", Vector3(300, 0, 300), 0.0, 1.0)
	var reset_probe := Vector3(500, 0, 500)
	var seed_height: float = _terrain.data.get_height(reset_probe)
	_sculpt_brush.size = 40.0
	_sculpt_brush.strength = 1.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(490, 0, 490), Vector3(510, 0, 510), 10)
	report["reset_stroke_changed_height"] = \
		absf(_terrain.data.get_height(reset_probe) - seed_height) > 0.5
	_reset_world_confirmed()
	report["reset_props_gone"] = _props_store.count() == 0
	report["reset_regions"] = _terrain.data.get_region_count()
	report["reset_height_back_to_seed"] = \
		absf(_terrain.data.get_height(reset_probe) - seed_height) < 0.001
	report["reset_materials_kept"] = FileAccess.file_exists(
		_settings.world_data_path.path_join("materials.json"))
	report["reset_backup_exists"] = DirAccess.dir_exists_absolute(
		_settings.world_data_path.path_join(".backups/slot-1"))
	_write_report(report_path, report)
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(report_path + ".png")
	_shutdown()


## Visual before/after demo of the new tools (`brushdemo=<png prefix>`).
func _run_brush_demo(prefix: String) -> void:
	for i: int in 30:
		await get_tree().process_frame
	_set_mode(MODE_SCULPT)
	var frame := func(eye: Vector3, target: Vector3) -> void:
		_camera.jump_to(Transform3D.IDENTITY.translated(eye).looking_at(target, Vector3.UP))
	var shot := func(name: String) -> void:
		for i: int in 8:
			await get_tree().process_frame
		_save_screenshot("%s_%s.png" % [prefix, name])

	# Stage 1: a hill and flat ground — then Ramp between them.
	_sculpt_brush.size = 70.0
	_sculpt_brush.strength = 1.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(350, 0, 350), Vector3(350, 0, 350), 45)
	frame.call(Vector3(560, 110, 560), Vector3(400, 15, 400))
	await shot.call("1_before_ramp")
	var hill_h: float = _terrain.data.get_height(Vector3(350, 0, 350))
	_sculpt_brush.size = 36.0
	_sculpt_mode.debug_ramp(
		Vector3(480, _terrain.data.get_height(Vector3(480, 0, 480)), 480),
		Vector3(350, hill_h, 350))
	await shot.call("2_ramp")

	# Stage 2: Terrace a fresh hill.
	_sculpt_brush.size = 70.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(540, 0, 290), Vector3(540, 0, 290), 45)
	frame.call(Vector3(650, 90, 400), Vector3(540, 20, 290))
	await shot.call("3_before_terrace")
	_sculpt_mode.terrace_step = 6.0
	_sculpt_brush.size = 90.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.TERRACE,
		Vector3(540, 0, 290), Vector3(540, 0, 290), 50)
	await shot.call("4_terrace")

	# Stage 3: Blend a jagged spike away.
	_sculpt_brush.size = 18.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.MOUNTAIN,
		Vector3(430, 0, 540), Vector3(450, 0, 560), 30)
	frame.call(Vector3(520, 70, 640), Vector3(440, 12, 550))
	await shot.call("5_before_blend")
	_sculpt_brush.size = 70.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.BLEND,
		Vector3(430, 0, 540), Vector3(450, 0, 560), 45)
	await shot.call("6_blend")

	# Stage 4: hard region seam, then Feather.
	_sculpt_brush.size = 130.0
	_sculpt_brush.strength = 1.5
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(990, 0, 470), Vector3(1023, 0, 470), 35)
	_terrain.data.add_region_blank(Vector2i(1, 0), true)
	frame.call(Vector3(950, 85, 620), Vector3(1070, 5, 460))
	await shot.call("7_hard_seam")
	_sculpt_mode.feather_width = 72.0
	_sculpt_mode.debug_feather(Vector3(1100, 0, 470))
	await shot.call("8_feathered")
	_shutdown()


## Post-M5 tools verification: flat start, ramp, terrace, sharpen, blend,
## seam feather, prop XYZ. Run on a temp worlddir.
func _run_tools_test(report_path: String) -> void:
	for i: int in 30:
		await get_tree().process_frame
	var report: Dictionary = {}
	_set_mode(MODE_SCULPT)

	# Flat start.
	report["flat_height_zero"] = absf(_terrain.data.get_height(Vector3(512, 0, 512))) < 0.001
	report["flat_regions"] = _terrain.data.get_region_count()

	# Build a hill so ramp/terrace/sharpen have relief to work with.
	_sculpt_brush.size = 60.0
	_sculpt_brush.strength = 1.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(400, 0, 400), Vector3(400, 0, 400), 40)
	var hill: float = _terrain.data.get_height(Vector3(400, 0, 400))
	report["hill_height"] = hill

	# Ramp from flat ground (300,300, h=0) up to the hill top.
	var a := Vector3(300, _terrain.data.get_height(Vector3(300, 0, 300)), 300)
	var b := Vector3(400, hill, 400)
	_sculpt_brush.size = 30.0
	_sculpt_mode.debug_ramp(a, b)
	var mid: float = _terrain.data.get_height(Vector3(350, 0, 350))
	var mid_target: float = (a.y + b.y) * 0.5
	report["ramp_mid"] = mid
	report["ramp_mid_target"] = mid_target
	report["ramp_mid_ok"] = absf(mid - mid_target) < 3.0
	var monotonic: bool = true
	var prev: float = -INF
	for i: int in 5:
		var t: float = 0.1 + 0.2 * float(i)
		var h: float = _terrain.data.get_height(a.lerp(b, t))
		if h < prev - 1.5:
			monotonic = false
		prev = h
	report["ramp_monotonic"] = monotonic

	# Terrace the hill's flank; heights should cluster on step multiples.
	_sculpt_mode.terrace_step = 5.0
	_sculpt_brush.size = 80.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.TERRACE,
		Vector3(380, 0, 380), Vector3(420, 0, 420), 40)
	var on_step: int = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i: int in 20:
		var p := Vector3(400 + rng.randf_range(-30, 30), 0, 400 + rng.randf_range(-30, 30))
		var frac: float = fposmod(_terrain.data.get_height(p), 5.0)
		if minf(frac, 5.0 - frac) < 1.0:
			on_step += 1
	report["terrace_on_step"] = on_step
	report["terrace_ok"] = on_step >= 14

	# Sharpen recovers a smoothed-away peak (unsharp mask amplifies curvature).
	var probe := Vector3(700, 0, 700)
	_sculpt_brush.size = 16.0
	_sculpt_brush.strength = 0.8
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE, probe, probe, 15)
	_sculpt_brush.size = 40.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.SMOOTH, probe, probe, 25)
	var peak_smoothed: float = _terrain.data.get_height(probe)
	_sculpt_brush.strength = 1.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.SHARPEN, probe, probe, 40)
	var peak_sharpened: float = _terrain.data.get_height(probe)
	report["sharpen_relief_before"] = peak_smoothed
	report["sharpen_relief_after"] = peak_sharpened
	report["sharpen_ok"] = peak_sharpened > peak_smoothed * 1.05
	_sculpt_brush.strength = 1.0

	# Blend: knock down a sharp spike.
	_sculpt_brush.size = 20.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(600, 0, 600), Vector3(600, 0, 600), 40)
	var spike: float = _terrain.data.get_height(Vector3(600, 0, 600))
	_sculpt_brush.size = 60.0
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.BLEND,
		Vector3(600, 0, 600), Vector3(600, 0, 600), 40)
	var blended: float = _terrain.data.get_height(Vector3(600, 0, 600))
	report["blend_spike"] = spike
	report["blend_after"] = blended
	report["blend_ok"] = blended < spike * 0.8

	# Feather: raise the east edge of region (0,0), add flat region (1,0),
	# feather — seam midpoint lands halfway, anchors untouched.
	_sculpt_brush.size = 120.0
	_sculpt_brush.strength = 1.5
	await _sculpt_mode.debug_stroke(TerrainEditorDriver.Tool.RAISE,
		Vector3(1000, 0, 500), Vector3(1023, 0, 500), 30)
	_terrain.data.add_region_blank(Vector2i(1, 0), true)
	_sculpt_mode.feather_width = 64.0
	var a_anchor_pre: float = _terrain.data.get_height(Vector3(959.5, 0, 500))
	var b_anchor_pre: float = _terrain.data.get_height(Vector3(1088.5, 0, 500))
	var seam_pre: float = _terrain.data.get_height(Vector3(1024.5, 0, 500))
	_sculpt_mode.debug_feather(Vector3(1100, 0, 500))
	var seam_post: float = _terrain.data.get_height(Vector3(1024.5, 0, 500))
	var seam_target: float = (a_anchor_pre + b_anchor_pre) * 0.5
	report["feather_seam_pre"] = seam_pre
	report["feather_seam_post"] = seam_post
	report["feather_seam_target"] = seam_target
	report["feather_seam_ok"] = absf(seam_post - seam_target) < 1.5
	report["feather_anchor_stable"] = absf(
		_terrain.data.get_height(Vector3(959.5, 0, 500)) - a_anchor_pre) < 0.01
	_history.undo()
	report["feather_undo_ok"] = absf(
		_terrain.data.get_height(Vector3(1024.5, 0, 500)) - seam_pre) < 0.001

	# Prop XYZ manual edit path.
	_set_mode(MODE_LAYOUT)
	_props_store.add_prop("hut", Vector3(500, 0, 500), 0.0, 1.0)
	_layout_mode.debug_select(LayoutMode.SelKind.PROP, 0)
	_props_store.set_position(0, Vector3(333, 7, 444))
	_layout_mode.sync_gizmo_to_selection()
	var disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		_settings.world_data_path.path_join("props.json")))
	var disk_pos: Array = disk["props"][0]["position"]
	report["prop_xyz_ok"] = (
		absf(float(disk_pos[0]) - 333.0) < 0.01
		and absf(float(disk_pos[1]) - 7.0) < 0.01
		and absf(float(disk_pos[2]) - 444.0) < 0.01)

	report["fps"] = Engine.get_frames_per_second()
	_write_report(report_path, report)
	for i: int in 5:
		await get_tree().process_frame
	_save_screenshot(report_path + ".png")
	_shutdown()


## Max height difference in a 5-sample cross around a point (local relief).
func _local_relief(at: Vector3) -> float:
	var lo: float = INF
	var hi: float = -INF
	for offset: Vector2 in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
		var h: float = _terrain.data.get_height(at + Vector3(offset.x, 0, offset.y))
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo


func _run_diag(report_path: String) -> void:
	for i: int in 120:
		await get_tree().process_frame
	var report: Dictionary = {
		"fps": Engine.get_frames_per_second(),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"vertices": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"props": [],
		"water": [],
	}
	for child: Node in _props_root.get_children():
		(report["props"] as Array).append("%s pos=%s scale=%s" % [
			child.name, (child as Node3D).global_position, (child as Node3D).scale])
	for child: Node in _water_root.get_children():
		var mi: MeshInstance3D = child
		(report["water"] as Array).append("pos=%s mesh_size=%s" % [
			mi.global_position, (mi.mesh as PlaneMesh).size if mi.mesh is PlaneMesh else "?"])
	report["ring_visible"] = _cursor_ring.visible
	report["camera_pos"] = str(_camera.global_position)
	_write_report(report_path, report)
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


func _apply_look_state(nearest: bool, environment_on: bool, fog_on: bool) -> void:
	_on_nearest_toggled(nearest)
	_on_environment_toggled(environment_on)
	_on_fog_toggled(fog_on)


func _refresh_world_info() -> void:
	if _terrain == null:
		return
	_mode_bar.set_world_info("regions %d" % _terrain.data.get_region_count())
