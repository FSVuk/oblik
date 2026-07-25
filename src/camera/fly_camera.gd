class_name FlyCamera
extends Camera3D
## Free-fly editor camera (CLAUDE.md §9 M0): hold RMB to fly with WASD
## (Space up, C down, Shift boost), mouse wheel adjusts speed. Speed and
## transform persist via settings for the fast-boot directive (§2.4).

signal speed_changed(speed: float)

const SPEED_MIN: float = 1.0
const SPEED_MAX: float = 400.0
const SPEED_STEP: float = 1.15
const PITCH_LIMIT_DEG: float = 89.0

var move_speed: float = 24.0
var boost_multiplier: float = 4.0
var look_sensitivity: float = 0.25  # degrees per pixel

var _flying: bool = false
var _yaw_deg: float = 0.0
var _pitch_deg: float = 0.0


func _ready() -> void:
	near = 0.25
	far = 16384.0
	current = true


func is_flying() -> bool:
	return _flying


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		match mb.button_index:
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					_start_flying()
				else:
					_stop_flying()
			# Wheel = camera speed only while flying; when not flying the wheel
			# belongs to the brush (M1, Alex-approved binding).
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed and _flying:
					_adjust_speed(SPEED_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed and _flying:
					_adjust_speed(1.0 / SPEED_STEP)
	elif event is InputEventMouseMotion and _flying:
		var mm: InputEventMouseMotion = event
		_yaw_deg = wrapf(_yaw_deg - mm.relative.x * look_sensitivity, -180.0, 180.0)
		_pitch_deg = clampf(_pitch_deg - mm.relative.y * look_sensitivity, -PITCH_LIMIT_DEG, PITCH_LIMIT_DEG)
		rotation_degrees = Vector3(_pitch_deg, _yaw_deg, 0.0)


func _process(delta: float) -> void:
	if not _flying:
		return
	var dir := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		dir -= global_basis.z
	if Input.is_physical_key_pressed(KEY_S):
		dir += global_basis.z
	if Input.is_physical_key_pressed(KEY_A):
		dir -= global_basis.x
	if Input.is_physical_key_pressed(KEY_D):
		dir += global_basis.x
	if Input.is_physical_key_pressed(KEY_SPACE):
		dir += Vector3.UP
	if Input.is_physical_key_pressed(KEY_C):
		dir -= Vector3.UP
	if dir == Vector3.ZERO:
		return
	var speed: float = move_speed
	if Input.is_physical_key_pressed(KEY_SHIFT):
		speed *= boost_multiplier
	global_position += dir.normalized() * speed * delta


func apply_saved_state(settings: AppSettings) -> void:
	move_speed = clampf(settings.cam_move_speed, SPEED_MIN, SPEED_MAX)
	boost_multiplier = settings.cam_boost_multiplier
	look_sensitivity = settings.cam_look_sensitivity
	if settings.has_camera_transform:
		global_transform = settings.camera_transform
	_sync_angles_from_rotation()


func set_start_transform(t: Transform3D) -> void:
	global_transform = t
	_sync_angles_from_rotation()


func write_state_to(settings: AppSettings) -> void:
	settings.cam_move_speed = move_speed
	settings.camera_transform = global_transform
	settings.has_camera_transform = true


func _start_flying() -> void:
	_flying = true
	_sync_angles_from_rotation()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _stop_flying() -> void:
	_flying = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _adjust_speed(factor: float) -> void:
	move_speed = clampf(move_speed * factor, SPEED_MIN, SPEED_MAX)
	speed_changed.emit(move_speed)


func _sync_angles_from_rotation() -> void:
	_pitch_deg = rotation_degrees.x
	_yaw_deg = rotation_degrees.y
	rotation_degrees = Vector3(_pitch_deg, _yaw_deg, 0.0)
