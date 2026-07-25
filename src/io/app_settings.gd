class_name AppSettings
extends RefCounted
## User-local settings (CLAUDE.md §7.2). Lives next to the project (dev) or the
## executable (exported build), gitignored; settings.template.json is the committed
## source of defaults and is merged under whatever the user file contains.

const SETTINGS_FILE: String = "settings.json"
const TEMPLATE_RES: String = "res://settings.template.json"

var version: int = 1
var world_data_path: String = ""
var export_path: String = ""
## The published truth (M5 workspaces): publish/import target, never a sandbox.
var vz_world_path: String = "C:/Users/alexa/Documents/Vanzemla/godot/world/terrain"
var sandbox_root: String = "C:/Users/alexa/Documents/Zemljar-worlds"
var world_cameras: Dictionary = {}  # normalized world path -> 12-float array
var autosave_minutes: float = 3.0
var undo_history: int = 32

var cam_move_speed: float = 24.0
var cam_boost_multiplier: float = 4.0
var cam_look_sensitivity: float = 0.25
var has_camera_transform: bool = false
var camera_transform: Transform3D = Transform3D.IDENTITY

var hotkey_overrides: Dictionary = {}

var ll_nearest_filter: bool = true
var ll_environment_on: bool = true
var ll_fog_on: bool = true
var ll_panel_visible: bool = false
var ui_materials_visible: bool = true
var ui_minimap_visible: bool = true

var sculpt_tool: int = 0
var sculpt_size: float = 30.0
var sculpt_strength: float = 0.4
var sculpt_gamma: float = 1.0
var sculpt_terrace_step: float = 4.0
var sculpt_feather_width: float = 64.0

var active_mode: int = 0  # 0 sculpt, 1 material, 2 layout
var bookmarks: Array = [null, null, null, null, null, null, null, null]
var mat_tool: int = 5     # TerrainEditorDriver.Tool.PAINT_BASE
var mat_size: float = 12.0
var mat_strength: float = 0.5
var mat_gamma: float = 1.0
var selected_material: int = 0
var tint_color: Color = Color(0.8, 0.35, 0.25)


static func settings_path() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://").path_join(SETTINGS_FILE)
	return OS.get_executable_path().get_base_dir().path_join(SETTINGS_FILE)


static func load_or_create() -> AppSettings:
	var settings := AppSettings.new()
	var merged: Dictionary = _read_json(TEMPLATE_RES)
	var user_path: String = settings_path()
	var first_boot: bool = not FileAccess.file_exists(user_path)
	if not first_boot:
		merged = _deep_merge(merged, _read_json(user_path))
	settings._apply_dict(merged)
	if first_boot:
		settings.save()
	return settings


func save() -> void:
	var out: Dictionary = {
		"version": version,
		"world_data_path": world_data_path,
		"export_path": export_path,
		"vz_world_path": vz_world_path,
		"sandbox_root": sandbox_root,
		"world_cameras": world_cameras.duplicate(),
		"autosave_minutes": autosave_minutes,
		"undo_history": undo_history,
		"camera": {
			"move_speed": cam_move_speed,
			"boost_multiplier": cam_boost_multiplier,
			"look_sensitivity": cam_look_sensitivity,
			"last_transform": _transform_to_array(camera_transform) if has_camera_transform else null,
		},
		"hotkey_overrides": hotkey_overrides,
		"look_lab": {
			"nearest_filter": ll_nearest_filter,
			"environment_on": ll_environment_on,
			"fog_on": ll_fog_on,
			"panel_visible": ll_panel_visible,
		},
		"sculpt": {
			"tool": sculpt_tool,
			"size": sculpt_size,
			"strength": sculpt_strength,
			"gamma": sculpt_gamma,
			"terrace_step": sculpt_terrace_step,
			"feather_width": sculpt_feather_width,
		},
		"material": {
			"tool": mat_tool,
			"size": mat_size,
			"strength": mat_strength,
			"gamma": mat_gamma,
			"selected": selected_material,
			"tint_color": tint_color.to_html(false),
		},
		"active_mode": active_mode,
		"ui": {
			"materials_visible": ui_materials_visible,
			"minimap_visible": ui_minimap_visible,
		},
		"bookmarks": bookmarks.duplicate(),
	}
	var file := FileAccess.open(settings_path(), FileAccess.WRITE)
	if file == null:
		push_error("AppSettings: cannot write %s (error %d)" % [settings_path(), FileAccess.get_open_error()])
		return
	file.store_string(JSON.stringify(out, "  "))
	file.close()


func _apply_dict(d: Dictionary) -> void:
	version = int(d.get("version", version))
	world_data_path = str(d.get("world_data_path", world_data_path))
	export_path = str(d.get("export_path", export_path))
	vz_world_path = str(d.get("vz_world_path", vz_world_path))
	sandbox_root = str(d.get("sandbox_root", sandbox_root))
	var cams: Variant = d.get("world_cameras", {})
	if cams is Dictionary:
		world_cameras = cams
	autosave_minutes = float(d.get("autosave_minutes", autosave_minutes))
	undo_history = int(d.get("undo_history", undo_history))
	var cam: Dictionary = d.get("camera", {})
	cam_move_speed = float(cam.get("move_speed", cam_move_speed))
	cam_boost_multiplier = float(cam.get("boost_multiplier", cam_boost_multiplier))
	cam_look_sensitivity = float(cam.get("look_sensitivity", cam_look_sensitivity))
	var last: Variant = cam.get("last_transform", null)
	if last is Array and (last as Array).size() == 12:
		camera_transform = _array_to_transform(last)
		has_camera_transform = true
	hotkey_overrides = d.get("hotkey_overrides", {})
	var look: Dictionary = d.get("look_lab", {})
	ll_nearest_filter = bool(look.get("nearest_filter", ll_nearest_filter))
	ll_environment_on = bool(look.get("environment_on", ll_environment_on))
	ll_fog_on = bool(look.get("fog_on", ll_fog_on))
	ll_panel_visible = bool(look.get("panel_visible", ll_panel_visible))
	var sculpt: Dictionary = d.get("sculpt", {})
	sculpt_tool = clampi(int(sculpt.get("tool", sculpt_tool)), 0, TerrainEditorDriver.Tool.size() - 1)
	sculpt_size = float(sculpt.get("size", sculpt_size))
	sculpt_strength = float(sculpt.get("strength", sculpt_strength))
	sculpt_gamma = float(sculpt.get("gamma", sculpt_gamma))
	sculpt_terrace_step = float(sculpt.get("terrace_step", sculpt_terrace_step))
	sculpt_feather_width = float(sculpt.get("feather_width", sculpt_feather_width))
	var material: Dictionary = d.get("material", {})
	mat_tool = clampi(int(material.get("tool", mat_tool)), 0, TerrainEditorDriver.Tool.size() - 1)
	mat_size = float(material.get("size", mat_size))
	mat_strength = float(material.get("strength", mat_strength))
	mat_gamma = float(material.get("gamma", mat_gamma))
	selected_material = clampi(int(material.get("selected", selected_material)), 0, MaterialDef.MAX_ID)
	tint_color = Color.from_string(str(material.get("tint_color", "")), tint_color)
	active_mode = clampi(int(d.get("active_mode", active_mode)), 0, 3)
	var ui: Dictionary = d.get("ui", {})
	ui_materials_visible = bool(ui.get("materials_visible", ui_materials_visible))
	ui_minimap_visible = bool(ui.get("minimap_visible", ui_minimap_visible))
	var marks: Variant = d.get("bookmarks", [])
	if marks is Array:
		for i: int in mini((marks as Array).size(), bookmarks.size()):
			var entry: Variant = marks[i]
			if entry is Array and (entry as Array).size() == 12:
				bookmarks[i] = entry


func set_world_camera(world_path: String, t: Transform3D) -> void:
	world_cameras[WorldDirs.normalize(world_path)] = _transform_to_array(t)


## Transform3D, or null when this world has no remembered camera.
func get_world_camera(world_path: String) -> Variant:
	var entry: Variant = world_cameras.get(WorldDirs.normalize(world_path))
	if entry is Array and (entry as Array).size() == 12:
		return _array_to_transform(entry)
	return null


func set_bookmark(slot: int, t: Transform3D) -> void:
	if slot >= 0 and slot < bookmarks.size():
		bookmarks[slot] = _transform_to_array(t)


func has_bookmark(slot: int) -> bool:
	return slot >= 0 and slot < bookmarks.size() and bookmarks[slot] is Array


func get_bookmark(slot: int) -> Transform3D:
	return _array_to_transform(bookmarks[slot])


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


static func _deep_merge(base: Dictionary, over: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	for key: Variant in over.keys():
		if out.get(key) is Dictionary and over[key] is Dictionary:
			out[key] = _deep_merge(out[key], over[key])
		else:
			out[key] = over[key]
	return out


static func _transform_to_array(t: Transform3D) -> Array:
	var b := t.basis
	return [
		b.x.x, b.x.y, b.x.z,
		b.y.x, b.y.y, b.y.z,
		b.z.x, b.z.y, b.z.z,
		t.origin.x, t.origin.y, t.origin.z,
	]


static func _array_to_transform(a: Array) -> Transform3D:
	var b := Basis(
		Vector3(a[0], a[1], a[2]),
		Vector3(a[3], a[4], a[5]),
		Vector3(a[6], a[7], a[8])
	)
	return Transform3D(b.orthonormalized(), Vector3(a[9], a[10], a[11]))
