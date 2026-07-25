class_name CursorRing
extends MeshInstance3D
## Brush cursor: a terrain-conforming ring rebuilt each frame as an
## ImmediateMesh ribbon whose vertices sample terrain.data.get_height() around
## the circle — so the ring hugs slopes and reads the true brush footprint.
##
## Why a mesh: Decal nodes don't render on the GL Compatibility renderer, and
## Terrain3D's built-in shader decal (_editor_decal_* uniforms) is stripped
## from the runtime-generated shader — both verified, see KNOWN_ISSUES T3D-4.

const SEGMENTS: int = 96
const CENTER_SEGMENTS: int = 20
const CENTER_RADIUS: float = 0.45
const GROUND_LIFT: float = 0.35
const RING_ALPHA: float = 0.85

const TOOL_COLORS: Dictionary = {
	TerrainEditorDriver.Tool.RAISE: Color(0.55, 0.95, 0.55),
	TerrainEditorDriver.Tool.LOWER: Color(0.95, 0.60, 0.45),
	TerrainEditorDriver.Tool.SMOOTH: Color(0.60, 0.75, 0.95),
	TerrainEditorDriver.Tool.FLATTEN: Color(0.95, 0.90, 0.50),
	TerrainEditorDriver.Tool.MOUNTAIN: Color(0.85, 0.60, 0.95),
	TerrainEditorDriver.Tool.PAINT_BASE: Color(0.95, 0.75, 0.35),
	TerrainEditorDriver.Tool.SPRAY_OVERLAY: Color(0.45, 0.90, 0.80),
	TerrainEditorDriver.Tool.TINT: Color(0.95, 0.55, 0.75),
}

var _terrain: Terrain3D = null
var _ring_mesh: ImmediateMesh = null


func setup(terrain: Terrain3D) -> void:
	_terrain = terrain


func _ready() -> void:
	_ring_mesh = ImmediateMesh.new()
	mesh = _ring_mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = mat
	visible = false


## One call per frame from SculptMode with the complete cursor state.
func update_state(hit: Vector3, valid: bool, size_m: float,
		tool: TerrainEditorDriver.Tool, _brush_texture: Texture2D) -> void:
	update_simple(hit, valid, size_m, TOOL_COLORS.get(tool, Color.WHITE))


## Brush-less cursor for Layout mode: a small placement marker in any color.
func update_simple(hit: Vector3, valid: bool, size_m: float, base_color: Color) -> void:
	visible = valid
	if not valid or _terrain == null:
		return
	var color: Color = base_color
	color.a = RING_ALPHA
	var radius: float = maxf(size_m * 0.5, 0.6)
	var width: float = maxf(radius * 0.05, 0.3)
	_ring_mesh.clear_surfaces()
	_add_ring(hit, radius, width, color)
	if radius > CENTER_RADIUS * 4.0:
		var center_color: Color = color
		center_color.a = 0.65
		_add_ring(hit, CENTER_RADIUS, 0.18, center_color)


func _add_ring(center: Vector3, radius: float, width: float, color: Color) -> void:
	_ring_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i: int in SEGMENTS + 1:
		var angle: float = TAU * float(i) / float(SEGMENTS)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var outer: Vector3 = center + dir * radius
		var inner: Vector3 = center + dir * (radius - width)
		outer.y = _ground_y(outer, center.y)
		inner.y = _ground_y(inner, center.y)
		_ring_mesh.surface_set_color(color)
		_ring_mesh.surface_add_vertex(outer)
		_ring_mesh.surface_set_color(color)
		_ring_mesh.surface_add_vertex(inner)
	_ring_mesh.surface_end()


func _ground_y(at: Vector3, fallback_y: float) -> float:
	var h: float = _terrain.data.get_height(at)
	if is_nan(h):
		return fallback_y + GROUND_LIFT
	return h + GROUND_LIFT
