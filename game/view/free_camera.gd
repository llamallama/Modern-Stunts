class_name FreeCamera
extends RefCounted
## The debug views' free-flying camera; its keys are in build_help's text.

const TILE := TrackScenery.TILE
const MOVE_SPEED := 5.0
const FAST_FACTOR := 5.0  # with Ctrl held
const LOOK_KEY_SPEED := 0.8
const WHEEL_STEP := 8.0

var camera: Camera3D
var help: Label
var _yaw := 0.0
var _pitch := -0.6
var _roll := 0.0
var _speed := MOVE_SPEED


func build_help(parent: Node) -> void:
	var layer := CanvasLayer.new()
	help = Label.new()
	help.text = "Up/Down: forward/back   Left/Right: turn (Shift: strafe)   A/S: roll   W/R: tilt up/down   Z/C: up/down\nMouse drag: look   wheel: forward/back   PageUp/PageDown: speed   Ctrl: faster   1 top view   2 south view   3 north view   4 ground level   H hide this"
	help.position = Vector2(12, 8)
	help.add_theme_color_override("font_color", Color.WHITE)
	help.add_theme_color_override("font_outline_color", Color.BLACK)
	help.add_theme_constant_override("outline_size", 6)
	layer.add_child(help)
	parent.add_child(layer)


func set_pose(pos: Vector3, yaw: float, pitch: float) -> void:
	camera.position = pos
	_yaw = yaw
	_pitch = pitch
	_roll = 0.0
	camera.rotation = Vector3(_pitch, _yaw, _roll)


## After the drive view moved the camera.
func sync_from_camera() -> void:
	_yaw = camera.rotation.y
	_pitch = camera.rotation.x
	_roll = camera.rotation.z


func process(delta: float) -> void:
	var side := _key_axis(KEY_LEFT, KEY_RIGHT)
	var strafing := Input.is_key_pressed(KEY_SHIFT)
	var move := Vector3(side if strafing else 0.0, _key_axis(KEY_C, KEY_Z), _key_axis(KEY_UP, KEY_DOWN))
	var turn := 0.0 if strafing else side
	var roll := _key_axis(KEY_S, KEY_A)  # A banks left (positive Z rotation)
	var tilt := _key_axis(KEY_R, KEY_W)
	if roll != 0.0 or tilt != 0.0 or turn != 0.0:
		_yaw -= turn * LOOK_KEY_SPEED * delta
		_roll += roll * LOOK_KEY_SPEED * delta
		_pitch = clampf(_pitch + tilt * LOOK_KEY_SPEED * delta, -PI / 2, PI / 2)
		camera.rotation = Vector3(_pitch, _yaw, _roll)
	if move == Vector3.ZERO:
		return
	var basis := camera.global_transform.basis
	var boost := FAST_FACTOR if Input.is_key_pressed(KEY_CTRL) else 1.0 
	camera.position += (basis.x * move.x + Vector3.UP * move.y + basis.z * move.z) * _speed * boost * delta


func _key_axis(neg: Key, pos: Key) -> float:
	return float(Input.is_key_pressed(pos)) - float(Input.is_key_pressed(neg))


## H toggles the key list only outside the drive view.
func input(event: InputEvent, driving: bool) -> void:
	if event is InputEventMouseMotion and event.button_mask != 0:
		_yaw -= event.relative.x * 0.004
		_pitch = clampf(_pitch - event.relative.y * 0.004, -PI / 2, PI / 2)
		camera.rotation = Vector3(_pitch, _yaw, _roll)
	elif event is InputEventMouseButton and event.pressed:
		var forward := -camera.global_transform.basis.z
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.position += forward * WHEEL_STEP
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.position -= forward * WHEEL_STEP
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1:  # straight down over the middle of the map
				set_pose(Vector3(15 * TILE, 330, -15 * TILE), 0.0, -PI / 2)
			KEY_2:  # oblique from the south
				set_pose(Vector3(15 * TILE, 90, 12 * TILE), 0.0, -0.7)
			KEY_3:  # oblique from the north, facing south
				set_pose(Vector3(15 * TILE, 90, -42 * TILE), PI, -0.7)
			KEY_4:  # low, ground level
				set_pose(Vector3(15 * TILE, 8, 4 * TILE), 0.0, -0.1)
			KEY_PAGEUP:
				_speed *= 2.0
			KEY_PAGEDOWN:
				_speed /= 2.0
			KEY_H:
				if not driving:
					help.visible = not help.visible
