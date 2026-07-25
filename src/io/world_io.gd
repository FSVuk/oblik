class_name WorldIO
extends RefCounted
## World open/create (CLAUDE.md §4, §9 M0). The world dir is the single source of
## truth shared with vz-godot; Zemljar owns all writes to it. Region size 1024 and
## the M0 test heightmap import both live here. All Terrain3D calls verified
## against the vendored 1.0.2 demo/editor scripts and the stable API docs.

const REGION_SIZE: int = 1024
## Frozen at M4 (Alex, 2026-07-25) after the M0 look tests — changing this
## laterally rescales the entire world (§3). Also stamped into the export
## manifest.
const VERTEX_SPACING: float = 1.0


class OpenResult:
	var terrain: Terrain3D = null
	var created: bool = false
	var region_count: int = 0


## `skip_bootstrap` leaves a fresh dir truly empty (no placeholder materials,
## no test heightmap) — used by the round-trip import test.
static func open_or_create(settings: AppSettings, parent: Node3D,
		skip_bootstrap: bool = false) -> OpenResult:
	var result := OpenResult.new()
	var world_dir: String = settings.world_data_path
	if world_dir.is_empty():
		push_error("WorldIO: world_data_path is empty in settings.json")
		return result
	if DirAccess.make_dir_recursive_absolute(world_dir) != OK:
		push_error("WorldIO: cannot create world dir %s" % world_dir)
		return result

	# First boot of a fresh world dir: give it the placeholder material set so
	# the palette and terrain have something to show (§12 first texture set).
	if not skip_bootstrap and not FileAccess.file_exists(world_dir.path_join("materials.json")):
		PlaceholderTextures.generate(world_dir)

	var terrain := Terrain3D.new()
	terrain.name = "Terrain3D"
	parent.add_child(terrain)

	# Auto-shader stays off: an unpainted control map means base ID 0 everywhere,
	# which is the predictable Look Lab baseline. Material variety arrives with
	# M2 painting, not shader heuristics.
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.material.auto_shader = false
	terrain.material.set_shader_param("blend_sharpness", 0.95)
	terrain.assets = Terrain3DAssets.new()
	terrain.region_size = REGION_SIZE
	terrain.vertex_spacing = VERTEX_SPACING

	# Assigning data_directory loads any region files already present.
	terrain.data_directory = world_dir

	if terrain.data.get_region_count() == 0 and not skip_bootstrap:
		_create_flat_start(terrain)
		terrain.data.save_directory(world_dir)
		result.created = true

	result.terrain = terrain
	result.region_count = terrain.data.get_region_count()
	return result


## Fresh worlds start totally flat at 0 m (Alex, 2026-07-25 — replaced the
## M0-era FBM look-test hills): one blank region at the origin.
static func _create_flat_start(terrain: Terrain3D) -> void:
	terrain.data.add_region_blank(Vector2i.ZERO, true)


## Spawn looking at the center of the first active region, from a raised
## south-east shoulder. Used when settings has no saved camera transform.
static func default_camera_transform(terrain: Terrain3D) -> Transform3D:
	var center := Vector3(REGION_SIZE * 0.5, 0.0, REGION_SIZE * 0.5)
	var locations: Array[Vector2i] = terrain.data.get_region_locations()
	if not locations.is_empty():
		var span: float = REGION_SIZE * terrain.vertex_spacing
		center = Vector3(
			(locations[0].x + 0.5) * span,
			0.0,
			(locations[0].y + 0.5) * span
		)
	var ground: float = terrain.data.get_height(center)
	if is_nan(ground):
		ground = 0.0
	center.y = ground
	var eye: Vector3 = center + Vector3(320.0, 150.0, 320.0)
	return Transform3D.IDENTITY.translated(eye).looking_at(center, Vector3.UP)
