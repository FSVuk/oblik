class_name WorldDirs
extends RefCounted
## Static utilities for the M5 workspace system: enumerating worlds (the
## published VZ dir + sandboxes under sandbox_root), recursive dir copy/delete,
## and name validation. Pure filesystem — no scene knowledge.

const VZ_BACKUPS_DIR: String = "_vz_backups"


static func normalize(path: String) -> String:
	return path.replace("\\", "/").simplify_path().to_lower()


static func is_same_dir(a: String, b: String) -> bool:
	return normalize(a) == normalize(b)


## [{name, path, is_vz}] — VZ first, then sandboxes alphabetically.
static func list_worlds(settings: AppSettings) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{
		"name": "Vanzemala (published)",
		"path": settings.vz_world_path,
		"is_vz": true,
	}]
	var dir := DirAccess.open(settings.sandbox_root)
	if dir == null:
		return out
	var names: PackedStringArray = dir.get_directories()
	names.sort()
	for name: String in names:
		if name == VZ_BACKUPS_DIR or name.begins_with("."):
			continue
		out.append({
			"name": name,
			"path": settings.sandbox_root.path_join(name),
			"is_vz": false,
		})
	return out


static func sandbox_path(settings: AppSettings, name: String) -> String:
	return settings.sandbox_root.path_join(name)


static func valid_new_name(name: String) -> bool:
	if name.is_empty() or name.length() > 40:
		return false
	for ch: String in name:
		if not (ch.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_-"):
			return false
	return true


## Recursive copy. `skip_top` filters top-level entry names only (".backups").
static func copy_dir(src: String, dst: String, skip_top: PackedStringArray = PackedStringArray()) -> Error:
	return _copy_walk(src, dst, skip_top, true)


static func _copy_walk(src: String, dst: String, skip_top: PackedStringArray,
		is_top: bool) -> Error:
	var dir := DirAccess.open(src)
	if dir == null:
		return DirAccess.get_open_error()
	var err: Error = DirAccess.make_dir_recursive_absolute(dst)
	if err != OK:
		return err
	for file_name: String in dir.get_files():
		if is_top and skip_top.has(file_name):
			continue
		err = DirAccess.copy_absolute(src.path_join(file_name), dst.path_join(file_name))
		if err != OK:
			return err
	for sub: String in dir.get_directories():
		if is_top and skip_top.has(sub):
			continue
		err = _copy_walk(src.path_join(sub), dst.path_join(sub), skip_top, false)
		if err != OK:
			return err
	return OK


static func remove_dir_recursive(path: String) -> Error:
	var dir := DirAccess.open(path)
	if dir == null:
		return DirAccess.get_open_error()
	for file_name: String in dir.get_files():
		var err: Error = DirAccess.remove_absolute(path.path_join(file_name))
		if err != OK:
			return err
	for sub: String in dir.get_directories():
		var err: Error = remove_dir_recursive(path.path_join(sub))
		if err != OK:
			return err
	return DirAccess.remove_absolute(path)
