class_name MaterialsRegistry
extends Node
## Loads materials.json from the world dir, drives the Terrain3D texture slots
## (slot index = material ID, CLAUDE.md §6/§7.1), and watches the file *and every
## referenced texture* for external edits — the M0 texture-iteration loop.
## Malformed input never crashes the app: warn and keep the last good state.

signal materials_changed(defs: Array[MaterialDef])
signal load_warning(message: String)

const POLL_SECONDS: float = 1.0
const TEXTURES_SUBDIR: String = "textures"

## Called before the actual disk write (session backup rotation, M5).
var backup_hook: Callable = Callable()

var _world_dir: String = ""
var _terrain: Terrain3D = null
var _defs: Array[MaterialDef] = []
var _doc_raw: Dictionary = {}          # top-level json minus materials — round-trips
var _albedo_textures: Dictionary = {}  # id (int) -> Texture2D, for the palette UI
var _watched_mtimes: Dictionary = {}   # abs path (String) -> mtime (int)
var _fallback_image: Image = null


func setup(world_dir: String, terrain: Terrain3D) -> void:
	_world_dir = world_dir
	_terrain = terrain


func _ready() -> void:
	var timer := Timer.new()
	timer.wait_time = POLL_SECONDS
	timer.autostart = true
	timer.timeout.connect(_on_watch_tick)
	add_child(timer)


func get_defs() -> Array[MaterialDef]:
	return _defs


func get_def(id: int) -> MaterialDef:
	for def: MaterialDef in _defs:
		if def.id == id:
			return def
	return null


func get_albedo_texture(id: int) -> Texture2D:
	return _albedo_textures.get(id)


## --- Write path (Material Manager, §9 M2) -------------------------------
## The Manager only ever writes materials.json; loading back through the same
## code path as external edits keeps in-app and hand-editing equivalent.

func save_materials() -> bool:
	if backup_hook.is_valid():
		backup_hook.call()
	var doc: Dictionary = _doc_raw.duplicate(true)
	doc["version"] = int(doc.get("version", 1))
	var out_materials: Array = []
	for def: MaterialDef in _defs:
		out_materials.append(def.to_dict())
	doc["materials"] = out_materials
	var file := FileAccess.open(_json_path(), FileAccess.WRITE)
	if file == null:
		load_warning.emit("cannot write materials.json (error %d)" % FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify(doc, "  "))
	file.close()
	load_and_apply()
	return true


## Next unused ID 0-31; IDs are forever, deprecated ones stay occupied (§7.1).
func next_free_id() -> int:
	for candidate: int in MaterialDef.MAX_ID + 1:
		if get_def(candidate) == null:
			return candidate
	return -1


func create_material() -> int:
	var id: int = next_free_id()
	if id < 0:
		load_warning.emit("All 32 material IDs are in use — deprecate instead of deleting (§7.1)")
		return -1
	var def := MaterialDef.new()
	def.id = id
	def.name = "material_%d" % id
	def.uv_scale = 0.1
	_defs.append(def)
	_defs.sort_custom(func(a: MaterialDef, b: MaterialDef) -> bool: return a.id < b.id)
	save_materials()
	return id


## Bring an external texture into the world dir (worlds are self-contained,
## §7.1 paths are world-relative). Returns the relative path, or "" on failure.
func import_texture(source_abs: String) -> String:
	var tex_dir: String = _world_dir.path_join(TEXTURES_SUBDIR)
	if source_abs.begins_with(_world_dir):
		return source_abs.trim_prefix(_world_dir).trim_prefix("/")
	if DirAccess.make_dir_recursive_absolute(tex_dir) != OK:
		load_warning.emit("cannot create %s" % tex_dir)
		return ""
	var file_name: String = source_abs.get_file()
	var dest: String = tex_dir.path_join(file_name)
	var suffix: int = 2
	while FileAccess.file_exists(dest) and not FileAccess.get_file_as_bytes(dest) == FileAccess.get_file_as_bytes(source_abs):
		dest = tex_dir.path_join("%s_%d.%s" % [
			file_name.get_basename(), suffix, file_name.get_extension()])
		suffix += 1
	if not FileAccess.file_exists(dest):
		if DirAccess.copy_absolute(source_abs, dest) != OK:
			load_warning.emit("failed to copy %s into the world dir" % file_name)
			return ""
	return TEXTURES_SUBDIR + "/" + dest.get_file()


func load_and_apply() -> void:
	var json_path: String = _json_path()
	if not FileAccess.file_exists(json_path):
		load_warning.emit("materials.json missing in %s" % _world_dir)
		return
	var file := FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		load_warning.emit("materials.json unreadable (error %d)" % FileAccess.get_open_error())
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary) or not (parsed.get("materials") is Array):
		load_warning.emit("materials.json malformed — keeping previous materials")
		return

	_doc_raw = (parsed as Dictionary).duplicate(true)
	_doc_raw.erase("materials")
	var new_defs: Array[MaterialDef] = []
	var seen_ids: Dictionary = {}
	for entry: Variant in (parsed["materials"] as Array):
		if not entry is Dictionary:
			continue
		var def: MaterialDef = MaterialDef.from_dict(entry)
		if def == null:
			load_warning.emit("materials.json: skipped invalid entry %s" % str(entry))
			continue
		if seen_ids.has(def.id):
			load_warning.emit("materials.json: duplicate id %d skipped" % def.id)
			continue
		seen_ids[def.id] = true
		new_defs.append(def)
	new_defs.sort_custom(func(a: MaterialDef, b: MaterialDef) -> bool: return a.id < b.id)

	_defs = new_defs
	_albedo_textures.clear()
	_apply_to_terrain()
	_rebuild_watchlist()
	materials_changed.emit(_defs)


func _apply_to_terrain() -> void:
	if _terrain == null:
		return
	if _terrain.assets == null:
		_terrain.assets = Terrain3DAssets.new()
	for def: MaterialDef in _defs:
		var asset := Terrain3DTextureAsset.new()
		asset.name = def.name
		var albedo_img: Image = _load_image(def.albedo, def.id)
		# Palette swatches are 2D canvas items and want the raw sRGB pixels.
		_albedo_textures[def.id] = ImageTexture.create_from_image(albedo_img)
		# Runtime ImageTextures get no sRGB flag on the GPU, so the 3D pipeline
		# would gamma-encode the already-encoded pixels (washed-out overbright
		# terrain). Pre-linearizing the upload copy replicates what the editor
		# import path does in hardware. Alpha (Terrain3D height) is untouched.
		var terrain_img: Image = albedo_img.duplicate()
		terrain_img.srgb_to_linear()
		terrain_img.generate_mipmaps()
		asset.albedo_texture = ImageTexture.create_from_image(terrain_img)
		if not def.normal.is_empty():
			# Normal maps are linear data — no color-space conversion.
			var normal_img: Image = _load_image(def.normal, def.id)
			normal_img.generate_mipmaps()
			asset.normal_texture = ImageTexture.create_from_image(normal_img)
		asset.uv_scale = def.uv_scale
		_terrain.assets.set_texture(def.id, asset)


## Images load from loose files in the world dir (never imported resources) so
## an external image editor save is picked up on the next poll.
func _load_image(rel_path: String, id: int) -> Image:
	var abs_path: String = _resolve(rel_path)
	var img: Image = null
	if FileAccess.file_exists(abs_path):
		img = Image.load_from_file(abs_path)
	if img == null or img.is_empty():
		load_warning.emit("material %d: missing texture %s" % [id, rel_path])
		img = _get_fallback_image()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


## 128px to match the placeholder set — Terrain3D packs all albedos into one
## texture array, so every slot must share the same size and format.
func _get_fallback_image() -> Image:
	if _fallback_image == null:
		_fallback_image = Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
		for y: int in 128:
			for x: int in 128:
				var odd: bool = ((x / 16) + (y / 16)) % 2 == 0
				_fallback_image.set_pixel(x, y, Color.MAGENTA if odd else Color.BLACK)
	return _fallback_image.duplicate()


func _json_path() -> String:
	return _world_dir.path_join("materials.json")


func _resolve(rel_path: String) -> String:
	if rel_path.is_absolute_path():
		return rel_path
	return _world_dir.path_join(rel_path)


func _rebuild_watchlist() -> void:
	_watched_mtimes.clear()
	_remember_mtime(_json_path())
	for def: MaterialDef in _defs:
		if not def.albedo.is_empty():
			_remember_mtime(_resolve(def.albedo))
		if not def.normal.is_empty():
			_remember_mtime(_resolve(def.normal))


func _remember_mtime(abs_path: String) -> void:
	if FileAccess.file_exists(abs_path):
		_watched_mtimes[abs_path] = FileAccess.get_modified_time(abs_path)


func _on_watch_tick() -> void:
	if _world_dir.is_empty():
		return
	for abs_path: String in _watched_mtimes.keys():
		# A file mid-save can be briefly absent (write-temp-then-move editors);
		# skip it this tick rather than reloading a half-written state.
		if not FileAccess.file_exists(abs_path):
			continue
		if FileAccess.get_modified_time(abs_path) != _watched_mtimes[abs_path]:
			load_and_apply()
			return
	# New materials.json appearing after being missing at boot also counts.
	if not _watched_mtimes.has(_json_path()) and FileAccess.file_exists(_json_path()):
		load_and_apply()
