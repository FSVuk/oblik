class_name BackupRotator
extends RefCounted
## Never-lose-work backups (M5, CLAUDE.md §2.1): three rotating whole-world
## slots. Session backups run once per world per session, lazily before the
## first disk write. Publish backups run unconditionally.
##
## Routing rule: Zemljar never creates NEW directories inside the vz-godot
## repo — the VZ world's backups go to <sandbox_root>/_vz_backups/, sandbox
## worlds get <world>/.backups/.

const SLOTS: int = 3
const DIR_NAME: String = ".backups"

static var _session_done: Dictionary = {}  # normalized world path -> true


static func ensure_session_backup(world_dir: String, settings: AppSettings) -> void:
	var key: String = WorldDirs.normalize(world_dir)
	if _session_done.get(key, false):
		return
	_session_done[key] = true
	var backups_root: String
	if WorldDirs.is_same_dir(world_dir, settings.vz_world_path):
		backups_root = settings.sandbox_root.path_join(WorldDirs.VZ_BACKUPS_DIR)
	else:
		backups_root = world_dir.path_join(DIR_NAME)
	var err: Error = rotate_into(backups_root, world_dir)
	if err != OK:
		push_warning("BackupRotator: session backup of %s failed (%s) — saving continues" % [
			world_dir, error_string(err)])


## Unconditional VZ backup — publish calls this before every replace.
static func backup_vz(settings: AppSettings) -> Error:
	return rotate_into(
		settings.sandbox_root.path_join(WorldDirs.VZ_BACKUPS_DIR),
		settings.vz_world_path)


static func rotate_into(backups_root: String, source_dir: String) -> Error:
	var err: Error = DirAccess.make_dir_recursive_absolute(backups_root)
	if err != OK:
		return err
	var oldest: String = backups_root.path_join("slot-%d" % SLOTS)
	if DirAccess.dir_exists_absolute(oldest):
		err = WorldDirs.remove_dir_recursive(oldest)
		if err != OK:
			return err
	for i: int in range(SLOTS - 1, 0, -1):
		var from: String = backups_root.path_join("slot-%d" % i)
		if DirAccess.dir_exists_absolute(from):
			err = DirAccess.rename_absolute(from, backups_root.path_join("slot-%d" % (i + 1)))
			if err != OK:
				return err
	return WorldDirs.copy_dir(source_dir, backups_root.path_join("slot-1"),
		PackedStringArray([DIR_NAME]))
