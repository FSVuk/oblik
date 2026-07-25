class_name WorldExporter
extends RefCounted
## The §7.3 export bundle — the entire Godot↔Rust boundary. Deterministic:
## identical world in → byte-identical bundle out (fixed iteration order, fixed
## key order, no timestamps). Runs from the Export button and headless via
## `-- export=<dir>`; chunked with frame-awaits so the UI stays alive.
##
## height.exr      32-bit float, REAL meters (Terrain3D export_image).
## material_id.png 8-bit grayscale; dominant ID per pixel. THE dominance rule
##                 lives here and only here: overlay if blend >= 0.5, else
##                 base. Void pixels (inside the rect, outside any region) are
##                 VOID_ID. Changing the rule later is a re-export, never a
##                 repaint (§7.3).
## world_manifest.json  format, rect origin, spacing, bounds, height range,
##                 dominance rule, water rects (approved 2026-07-25), embedded
##                 materials.json.

const FORMAT_VERSION: int = 1
const DOMINANCE_RULE: String = "overlay_if_blend>=0.5_else_base"
const VOID_ID: int = 255
const ROWS_PER_CHUNK: int = 64

signal progress(fraction: float)


func export_bundle(terrain: Terrain3D, world_dir: String, export_dir: String,
		water_manifest: Array) -> Dictionary:
	if DirAccess.make_dir_recursive_absolute(export_dir) != OK:
		return {"ok": false, "error": "cannot create export dir %s" % export_dir}
	var locations: Array[Vector2i] = terrain.data.get_region_locations()
	if locations.is_empty():
		return {"ok": false, "error": "no regions to export"}

	var region_size: int = terrain.region_size
	var spacing: float = terrain.vertex_spacing
	var lo := Vector2i(999999, 999999)
	var hi := Vector2i(-999999, -999999)
	for loc: Vector2i in locations:
		lo = Vector2i(mini(lo.x, loc.x), mini(lo.y, loc.y))
		hi = Vector2i(maxi(hi.x, loc.x), maxi(hi.y, loc.y))
	var size_px := Vector2i((hi.x - lo.x + 1) * region_size, (hi.y - lo.y + 1) * region_size)
	var origin := Vector2(lo.x * region_size * spacing, lo.y * region_size * spacing)

	# --- height.exr ---------------------------------------------------------
	var exr_path: String = export_dir.path_join("height.exr")
	var err: Error = terrain.data.export_image(exr_path, Terrain3DRegion.TYPE_HEIGHT)
	if err != OK:
		return {"ok": false, "error": "height export failed (%s)" % error_string(err)}
	var height_img: Image = Image.new()
	err = height_img.load_exr_from_buffer(FileAccess.get_file_as_bytes(exr_path))
	if err != OK:
		return {"ok": false, "error": "cannot re-read height.exr (%s)" % error_string(err)}
	if Vector2i(height_img.get_width(), height_img.get_height()) != size_px:
		return {"ok": false, "error": "height.exr rect %dx%d != computed %dx%d — origin would be wrong" % [
			height_img.get_width(), height_img.get_height(), size_px.x, size_px.y]}
	var h_min: float = INF
	var h_max: float = -INF
	for y: int in height_img.get_height():
		for x: int in height_img.get_width():
			var h: float = height_img.get_pixel(x, y).r
			h_min = minf(h_min, h)
			h_max = maxf(h_max, h)

	# --- material_id.png ----------------------------------------------------
	var id_img: Image = Image.create_empty(size_px.x, size_px.y, false, Image.FORMAT_L8)
	for y: int in size_px.y:
		var gz: float = origin.y + (float(y) + 0.5) * spacing
		for x: int in size_px.x:
			var gpos := Vector3(origin.x + (float(x) + 0.5) * spacing, 0.0, gz)
			var base: int = terrain.data.get_control_base_id(gpos)
			var id: int = VOID_ID
			if base >= 0 and base <= MaterialDef.MAX_ID:
				var blend: float = terrain.data.get_control_blend(gpos)
				var overlay: int = terrain.data.get_control_overlay_id(gpos)
				id = overlay if blend >= 0.5 else base
			id_img.set_pixel(x, y, Color8(id, id, id))
		if y % ROWS_PER_CHUNK == 0:
			progress.emit(float(y) / float(size_px.y))
			await (Engine.get_main_loop() as SceneTree).process_frame
	err = id_img.save_png(export_dir.path_join("material_id.png"))
	if err != OK:
		return {"ok": false, "error": "material_id.png save failed (%s)" % error_string(err)}

	# --- world_manifest.json ------------------------------------------------
	var materials_doc: Variant = JSON.parse_string(
		FileAccess.get_file_as_string(world_dir.path_join("materials.json")))
	var manifest: Dictionary = {
		"format_version": FORMAT_VERSION,
		"generator": "zemljar",
		"vertex_spacing": spacing,
		"region_size": region_size,
		"export_rect": {
			"origin_world": [origin.x, origin.y],
			"size_px": [size_px.x, size_px.y],
		},
		"world_bounds": {
			"min_region": [lo.x, lo.y],
			"max_region": [hi.x, hi.y],
		},
		"height_range": {"min": h_min, "max": h_max},
		"material_dominance": {"rule": DOMINANCE_RULE, "void_value": VOID_ID},
		"water": water_manifest,
		"materials": materials_doc if materials_doc is Dictionary else {},
	}
	var file := FileAccess.open(export_dir.path_join("world_manifest.json"), FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "cannot write world_manifest.json"}
	file.store_string(JSON.stringify(manifest, "  "))
	file.close()
	progress.emit(1.0)
	return {
		"ok": true,
		"size_px": size_px,
		"origin_world": origin,
		"height_min": h_min,
		"height_max": h_max,
		"files": ["height.exr", "material_id.png", "world_manifest.json"],
	}
