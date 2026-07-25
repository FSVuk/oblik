class_name LayoutMode
extends Node
## Layout mode (P) — CLAUDE.md §9 M3 + approved water volumes: place the §7.5
## scale-reference kit and lake rectangles, select, adjust, delete. No brush,
## no driver, no terrain undo (the fence): props/water have explicit
## select/delete and instant sidecar persistence instead.
##
## Bindings (contextual reuse of the frozen rows, inert while flying):
## H person, J hut, K long hall, L tower, M water volume; LMB on a model
## selects it (gizmo appears), LMB on ground places; Ctrl+LMB select nearest;
## Space cycles the gizmo (props: move/rotate, water: move/size); Delete
## removes selected; Esc deselects; [ ]/wheel rotate prop 15° (Shift: scale)
## — on water: surface height. Gizmo drags persist on release.

signal kind_changed(kind: int)
signal selection_changed
signal void_clicked

enum Kind { PERSON, HUT, HALL, TOWER, WATER }

const SHAPE_OF_KIND: Dictionary = {
	Kind.PERSON: "dummy_person",
	Kind.HUT: "hut",
	Kind.HALL: "long_hall",
	Kind.TOWER: "tower",
}
const RING_COLOR := Color(0.95, 0.95, 0.9)
const RING_COLOR_WATER := Color(0.5, 0.8, 0.95)
const NO_HIT_THRESHOLD: float = 3.0e38
const ROTATE_STEP: float = deg_to_rad(15.0)
const SCALE_STEP: float = 1.05
const SURFACE_STEP: float = 0.25
const WATER_SURFACE_LIFT: float = 0.5

enum SelKind { NONE, PROP, WATER }

var _terrain: Terrain3D = null
var _camera: FlyCamera = null
var _ring: CursorRing = null
var _props: PropsStore = null
var _water: WaterStore = null
var _gizmo: TransformGizmo = null

var _active: bool = false
var _kind: int = Kind.HUT
var _pending_rotation: float = 0.0
var _pending_scale: float = 1.0
var _hit: Vector3 = Vector3.ZERO
var _hit_valid: bool = false
var _sel_kind: int = SelKind.NONE
var _sel_index: int = -1


func setup(terrain: Terrain3D, camera: FlyCamera, ring: CursorRing,
		props: PropsStore, water: WaterStore, gizmo: TransformGizmo) -> void:
	_terrain = terrain
	_camera = camera
	_ring = ring
	_props = props
	_water = water
	_gizmo = gizmo
	_gizmo.translated.connect(_on_gizmo_translated)
	_gizmo.rotated.connect(_on_gizmo_rotated)
	_gizmo.sized.connect(_on_gizmo_sized)
	_gizmo.drag_ended.connect(_on_gizmo_drag_ended)
	_gizmo.mode_changed.connect(func() -> void: selection_changed.emit())


## World switch (M5): reassign the terrain ref ONLY — setup() connects the five
## gizmo signals exactly once at boot and must never run twice.
func retarget(terrain: Terrain3D) -> void:
	deselect()
	_terrain = terrain


func set_active(active: bool) -> void:
	if _active == active:
		return
	_active = active
	if not _active:
		deselect()


func gizmo_hint() -> String:
	if _sel_kind == SelKind.NONE:
		return ""
	var next: String = _gizmo.next_mode_name()
	if next.is_empty():
		return "gizmo: %s" % _gizmo.mode_name()
	return "gizmo: %s — Space: %s" % [_gizmo.mode_name(), next]


func get_kind() -> int:
	return _kind


func selection_kind() -> int:
	return _sel_kind


func selection_index() -> int:
	return _sel_index


func select_kind(kind: int) -> void:
	_kind = kind
	kind_changed.emit(kind)


func deselect() -> void:
	_props.select(-1)
	_water.select(-1)
	_sel_kind = SelKind.NONE
	_sel_index = -1
	_gizmo.detach()
	selection_changed.emit()


func delete_selected() -> void:
	match _sel_kind:
		SelKind.PROP:
			_props.remove_prop(_sel_index)
		SelKind.WATER:
			_water.remove_volume(_sel_index)
		_:
			return
	_sel_kind = SelKind.NONE
	_sel_index = -1
	_gizmo.detach()
	selection_changed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not _active or _terrain == null:
		return
	if event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event)


func _handle_key(key: InputEventKey) -> void:
	if not key.pressed or key.ctrl_pressed or key.echo:
		return
	if _camera.is_flying():
		return
	match key.physical_keycode:
		KEY_H:
			select_kind(Kind.PERSON)
		KEY_J:
			select_kind(Kind.HUT)
		KEY_K:
			select_kind(Kind.HALL)
		KEY_L:
			select_kind(Kind.TOWER)
		KEY_M:
			select_kind(Kind.WATER)
		KEY_DELETE:
			delete_selected()
			get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			deselect()
			get_viewport().set_input_as_handled()
		KEY_SPACE:
			if _sel_kind != SelKind.NONE:
				_gizmo.cycle_mode()
				get_viewport().set_input_as_handled()
		KEY_BRACKETLEFT:
			_adjust(false, key.shift_pressed)
		KEY_BRACKETRIGHT:
			_adjust(true, key.shift_pressed)


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if _camera.is_flying():
		return
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var ray_o: Vector3 = _camera.project_ray_origin(mb.position)
				var ray_d: Vector3 = _camera.project_ray_normal(mb.position)
				# Priority: gizmo handle → clicked model → place on ground.
				if _gizmo.try_begin_drag(ray_o, ray_d):
					get_viewport().set_input_as_handled()
				elif _pick_model(ray_o, ray_d):
					get_viewport().set_input_as_handled()
				elif _hit_valid:
					if mb.ctrl_pressed:
						_select_nearest()
					else:
						_place()
					get_viewport().set_input_as_handled()
				else:
					void_clicked.emit()
					get_viewport().set_input_as_handled()
			elif _gizmo.is_dragging():
				_gizmo.end_drag()
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				_adjust(true, mb.shift_pressed)
				get_viewport().set_input_as_handled()
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				_adjust(false, mb.shift_pressed)
				get_viewport().set_input_as_handled()


## Direct click-on-model selection (gizmo era): props by AABB, water by its
## surface rectangle; the nearest hit along the ray wins.
func _pick_model(ray_o: Vector3, ray_d: Vector3) -> bool:
	var best_kind: int = SelKind.NONE
	var best_index: int = -1
	var best_t: float = INF
	for i: int in _props.count():
		var aabb: AABB = _props.prop_aabb(i)
		var hit: Variant = aabb.intersects_ray(ray_o, ray_d)
		if hit != null:
			var t: float = ((hit as Vector3) - ray_o).length()
			if t < best_t:
				best_t = t
				best_kind = SelKind.PROP
				best_index = i
	for i: int in _water.count():
		if _water.pick(i, ray_o, ray_d):
			var surface_y: float = _water.get_volume(i)["surface_y"]
			var t: float = (surface_y - ray_o.y) / ray_d.y
			if t > 0.0 and t < best_t:
				best_t = t
				best_kind = SelKind.WATER
				best_index = i
	if best_kind == SelKind.NONE:
		return false
	_set_selection(best_kind, best_index)
	return true


func _place() -> void:
	if _kind == Kind.WATER:
		var index: int = _water.add_volume(
			Vector2(_hit.x, _hit.z), _hit.y + WATER_SURFACE_LIFT)
		_set_selection(SelKind.WATER, index)
	else:
		# Y snapped to the terrain via get_height (§7.5).
		var ground: float = _terrain.data.get_height(_hit)
		if is_nan(ground):
			ground = _hit.y
		var pos := Vector3(_hit.x, ground, _hit.z)
		var index: int = _props.add_prop(
			SHAPE_OF_KIND[_kind], pos, _pending_rotation, _pending_scale)
		_set_selection(SelKind.PROP, index)


func _select_nearest() -> void:
	var prop_index: int = _props.nearest_index(_hit)
	var water_index: int = _water.nearest_index(_hit)
	var prop_d: float = INF
	var water_d: float = INF
	if prop_index >= 0:
		var p: Vector3 = _props.get_prop(prop_index)["position"]
		prop_d = Vector2(p.x - _hit.x, p.z - _hit.z).length()
	if water_index >= 0:
		var c: Vector2 = _water.get_volume(water_index)["center"]
		water_d = Vector2(c.x - _hit.x, c.y - _hit.z).length()
	if prop_index < 0 and water_index < 0:
		deselect()
	elif prop_d <= water_d:
		_set_selection(SelKind.PROP, prop_index)
	else:
		_set_selection(SelKind.WATER, water_index)


func _set_selection(kind: int, index: int) -> void:
	_props.select(index if kind == SelKind.PROP else -1)
	_water.select(index if kind == SelKind.WATER else -1)
	_sel_kind = kind
	_sel_index = index
	match kind:
		SelKind.PROP:
			_gizmo.attach(_props.get_prop(index)["position"],
				[TransformGizmo.Mode.MOVE, TransformGizmo.Mode.ROTATE])
		SelKind.WATER:
			_gizmo.attach(_water_anchor(index),
				[TransformGizmo.Mode.MOVE, TransformGizmo.Mode.SIZE])
		_:
			_gizmo.detach()
	selection_changed.emit()


## Re-anchor the gizmo after external position edits (manual XYZ spinners).
func sync_gizmo_to_selection() -> void:
	match _sel_kind:
		SelKind.PROP:
			_gizmo.set_world_pos(_props.get_prop(_sel_index)["position"])
		SelKind.WATER:
			_gizmo.set_world_pos(_water_anchor(_sel_index))


func _water_anchor(index: int) -> Vector3:
	var v: Dictionary = _water.get_volume(index)
	var c: Vector2 = v["center"]
	return Vector3(c.x, v["surface_y"], c.y)


func _on_gizmo_translated(axis: Vector3, delta: float) -> void:
	match _sel_kind:
		SelKind.PROP:
			var pos: Vector3 = _props.get_prop(_sel_index)["position"] + axis * delta
			_props.set_position(_sel_index, pos, false)
			_gizmo.set_world_pos(pos)
		SelKind.WATER:
			var v: Dictionary = _water.get_volume(_sel_index)
			if axis == Vector3.UP:
				_water.set_surface_y(_sel_index, float(v["surface_y"]) + delta, false)
			else:
				var c: Vector2 = v["center"] + Vector2(axis.x, axis.z) * delta
				_water.set_center(_sel_index, c, false)
			_gizmo.set_world_pos(_water_anchor(_sel_index))


func _on_gizmo_rotated(axis: Vector3, delta: float) -> void:
	if _sel_kind == SelKind.PROP:
		_props.rotate_world(_sel_index, axis, delta, false)


## Water size handles grow the rect about its center (2x: both sides).
func _on_gizmo_sized(axis: Vector3, delta: float) -> void:
	if _sel_kind != SelKind.WATER:
		return
	var v: Dictionary = _water.get_volume(_sel_index)
	var size: Vector2 = v["size"]
	if axis == Vector3.UP:
		_water.set_surface_y(_sel_index, float(v["surface_y"]) + delta, false)
		_gizmo.set_world_pos(_water_anchor(_sel_index))
		return
	if absf(axis.x) > 0.5:
		size.x = maxf(size.x + delta * 2.0, 1.0)
	else:
		size.y = maxf(size.y + delta * 2.0, 1.0)
	_water.set_size(_sel_index, size, false)


func _on_gizmo_drag_ended() -> void:
	match _sel_kind:
		SelKind.PROP:
			_props.save()
		SelKind.WATER:
			_water.save()
	selection_changed.emit()


func _adjust(up: bool, alt_axis: bool) -> void:
	match _sel_kind:
		SelKind.PROP:
			var prop: Dictionary = _props.get_prop(_sel_index)
			if alt_axis:
				_props.set_scale(_sel_index,
					prop["scale"] * (SCALE_STEP if up else 1.0 / SCALE_STEP))
			else:
				_props.rotate_world(_sel_index, Vector3.UP,
					ROTATE_STEP if up else -ROTATE_STEP)
			selection_changed.emit()
		SelKind.WATER:
			var volume: Dictionary = _water.get_volume(_sel_index)
			var step: float = SURFACE_STEP * (0.2 if alt_axis else 1.0)
			_water.set_surface_y(_sel_index,
				volume["surface_y"] + (step if up else -step))
			selection_changed.emit()
		_:
			# Nothing selected: adjust the next-placement rotation/scale.
			if alt_axis:
				_pending_scale = clampf(
					_pending_scale * (SCALE_STEP if up else 1.0 / SCALE_STEP), 0.25, 4.0)
			else:
				_pending_rotation = wrapf(
					_pending_rotation + (ROTATE_STEP if up else -ROTATE_STEP), 0.0, TAU)
	get_viewport().set_input_as_handled()


## Test hooks: drive selection and gizmo-apply through the real code paths.
func debug_select(kind: int, index: int) -> void:
	_set_selection(kind, index)


func debug_apply_translate(axis: Vector3, delta: float) -> void:
	_on_gizmo_translated(axis, delta)
	_on_gizmo_drag_ended()


func debug_apply_rotate(axis: Vector3, delta: float) -> void:
	_on_gizmo_rotated(axis, delta)
	_on_gizmo_drag_ended()


func debug_apply_size(axis: Vector3, delta: float) -> void:
	_on_gizmo_sized(axis, delta)
	_on_gizmo_drag_ended()


func _process(_delta: float) -> void:
	if not _active or _terrain == null:
		return
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = _camera.project_ray_origin(mouse)
	var dir: Vector3 = _camera.project_ray_normal(mouse)
	if _gizmo.is_dragging():
		if _camera.is_flying():
			_gizmo.end_drag()
		else:
			_gizmo.update_drag(origin, dir)
		_ring.update_simple(_hit, false, 1.0, RING_COLOR)
		return
	var hit: Vector3 = _terrain.get_intersection(origin, dir, false)
	_hit_valid = (
		is_finite(hit.x) and absf(hit.x) < NO_HIT_THRESHOLD
		and not _camera.is_flying()
	)
	if _hit_valid:
		_hit = hit
	var color: Color = RING_COLOR_WATER if _kind == Kind.WATER else RING_COLOR
	var marker: float = WaterStore.DEFAULT_SIZE if _kind == Kind.WATER else 4.0
	_ring.update_simple(_hit, _hit_valid, marker, color)
