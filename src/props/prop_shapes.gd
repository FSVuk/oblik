class_name PropShapes
extends RefCounted
## The fixed §7.5 scale-reference kit: dummy_person (1.8 m), hut, long_hall,
## tower — composed at runtime from Godot primitive meshes, flat grey, ≤24
## faces each. THE FENCE: no asset files exist or ever will for these, no
## per-prop materials or textures, no model import. If a real prop system is
## ever wanted, that is a new conversation — do not grow this file into one.

const SHAPES: PackedStringArray = ["dummy_person", "hut", "long_hall", "tower"]

static var _grey: StandardMaterial3D = null
static var _selected: StandardMaterial3D = null


static func build(shape: String) -> Node3D:
	var root := Node3D.new()
	root.name = shape
	match shape:
		"dummy_person":
			_box(root, Vector3(0.45, 1.5, 0.25), Vector3(0, 0.75, 0))
			_box(root, Vector3(0.25, 0.3, 0.25), Vector3(0, 1.65, 0))
		"hut":
			_box(root, Vector3(6, 3, 6), Vector3(0, 1.5, 0))
			_prism(root, Vector3(7, 2, 7), Vector3(0, 4, 0))
		"long_hall":
			_box(root, Vector3(14, 4, 7), Vector3(0, 2, 0))
			_prism(root, Vector3(15, 2.5, 8), Vector3(0, 5.25, 0))
		"tower":
			_box(root, Vector3(4, 9, 4), Vector3(0, 4.5, 0))
			_prism(root, Vector3(5, 2, 5), Vector3(0, 10, 0))
		_:
			push_warning("PropShapes: unknown shape '%s'" % shape)
			_box(root, Vector3.ONE, Vector3(0, 0.5, 0))
	return root


static func set_highlighted(prop_root: Node3D, highlighted: bool) -> void:
	for child: Node in prop_root.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).material_override = (
				_selected_material() if highlighted else _grey_material()
			)


static func _box(parent: Node3D, size: Vector3, at: Vector3) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_add(parent, mesh, at)


static func _prism(parent: Node3D, size: Vector3, at: Vector3) -> void:
	var mesh := PrismMesh.new()
	mesh.size = size
	_add(parent, mesh, at)


static func _add(parent: Node3D, mesh: Mesh, at: Vector3) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.material_override = _grey_material()
	parent.add_child(instance)


static func _grey_material() -> StandardMaterial3D:
	if _grey == null:
		_grey = StandardMaterial3D.new()
		_grey.albedo_color = Color(0.62, 0.62, 0.65)
		_grey.roughness = 1.0
	return _grey


static func _selected_material() -> StandardMaterial3D:
	if _selected == null:
		_selected = StandardMaterial3D.new()
		_selected.albedo_color = Color(0.95, 0.85, 0.45)
		_selected.roughness = 1.0
	return _selected
