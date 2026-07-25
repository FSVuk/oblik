class_name PlaceholderTextures
extends RefCounted
## One-shot generator for the initial CC0-equivalent placeholder set (CLAUDE.md §12).
## Runs only when a world dir has no materials.json. Writes 8 retro 128px albedo PNGs
## into <world>/textures/ plus a §7.1-conformant materials.json. Justin's real
## textures later just replace these files — the registry hot-reloads them.

const TEX_SIZE: int = 128
const TEX_SUBDIR: String = "textures"

# name, base color, movement_cost, tags
const DEFS: Array = [
	["grass_dry", Color("#6b7f3f"), 1.0, []],
	["dirt", Color("#7a5c3d"), 1.0, []],
	["rock", Color("#6e6e72"), 1.5, []],
	["sand", Color("#cbb78a"), 1.3, []],
	["road_packed", Color("#8a8378"), 0.5, ["road"]],
	["scree", Color("#55524e"), 1.6, []],
	["ash", Color("#3d3a3f"), 1.1, []],
	["snow", Color("#e8e8ee"), 1.4, []],
]


static func generate(world_dir: String) -> bool:
	var tex_dir: String = world_dir.path_join(TEX_SUBDIR)
	if DirAccess.make_dir_recursive_absolute(tex_dir) != OK:
		push_error("PlaceholderTextures: cannot create %s" % tex_dir)
		return false

	var materials: Array = []
	for i: int in DEFS.size():
		var def: Array = DEFS[i]
		var file_rel: String = TEX_SUBDIR + "/%s_alb.png" % def[0]
		var img: Image = _make_albedo(i, def[1])
		if img.save_png(world_dir.path_join(file_rel)) != OK:
			push_error("PlaceholderTextures: failed to save %s" % file_rel)
			return false
		materials.append({
			"id": i,
			"name": def[0],
			"albedo": file_rel,
			"normal": null,
			"uv_scale": 0.1,
			"movement_cost": def[2],
			"tags": def[3],
		})

	var doc: Dictionary = {"version": 1, "materials": materials}
	var file := FileAccess.open(world_dir.path_join("materials.json"), FileAccess.WRITE)
	if file == null:
		push_error("PlaceholderTextures: cannot write materials.json")
		return false
	file.store_string(JSON.stringify(doc, "  "))
	file.close()
	return true


## Flat retro albedo: base color + deterministic value noise + sparse speckles.
## Alpha is Terrain3D's per-texture HEIGHT channel used for blend weighting —
## it must be spatially coherent, so placeholders keep it constant 0.5;
## per-pixel random alpha turns every material blend into uniform mud.
static func _make_albedo(seed_id: int, base: Color) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1394 + seed_id
	var img: Image = Image.create_empty(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	for y: int in TEX_SIZE:
		for x: int in TEX_SIZE:
			var n: float = rng.randf_range(-0.06, 0.06)
			var c: Color = base
			c.v = clampf(c.v * (1.0 + n), 0.0, 1.0)
			c.a = 0.5
			img.set_pixel(x, y, c)
	for _i: int in 40:
		var sx: int = rng.randi_range(1, TEX_SIZE - 2)
		var sy: int = rng.randi_range(1, TEX_SIZE - 2)
		var dark: float = rng.randf_range(-0.18, 0.18)
		for oy: int in range(-1, 2):
			for ox: int in range(-1, 2):
				var c: Color = img.get_pixel(sx + ox, sy + oy)
				c.v = clampf(c.v * (1.0 + dark), 0.0, 1.0)
				img.set_pixel(sx + ox, sy + oy, c)
	return img
