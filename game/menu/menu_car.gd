class_name MenuCar
extends RefCounted
## run_car_menu's turning car: the car's car0 shape (shape3d_load_car_shapes puts it in game3dshapes[124],
## the shape the menu draws) at carmenu_carpos, turned by ts_rotvec.z, seen through
## set_projection(36, 17, 320, 100) pitched by select_cliprect_rotate(0, polarAngle(pos.y, pos.z), 0)
## and clipped to carmenu_cliprect (columns 0-320, rows 0-95). Drawn by ShapeMesh at the window's
## resolution in a SubViewport over those rows of the 320x200 picture, with the menu's projection:
## focal length projectiondata9 = 160 cot(a) columns, projectiondata10 = 50 cot(b) rows about
## the centre (160, 50), a and b the half angles (deg << 11) / 360 >> 1.

## carmenu_carpos (dseg): x, y, z from the eye.
const CAR_POS := Vector3i(0, -840, 2880)
const CLIP_ROWS := 95
const CENTRE_ROW := 50

var viewport: SubViewport
var rect: TextureRect
var camera: Camera3D
var _meshes: ShapeMesh
var _root: Node3D
var _body: MeshInstance3D
var _wheels: MeshInstance3D
var _lines: MeshInstance3D
var _wheel_mesh := ArrayMesh.new()
var _shape: StuntsShape
var _paint := -1
var _facing := -1
var _fx := 0
var _fy := 0


func _init(screen: MenuScreen, data: StuntsData) -> void:
	_meshes = ViewRegistry.renderer("shape_mesh", data) as ShapeMesh
	_fx = _focal(36, 160)
	_fy = _focal(17, CENTRE_ROW)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	viewport.add_child(env)
	camera = Camera3D.new()
	camera.near = 1.0
	camera.far = 100.0
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	var pitch := BtoVm.polar_angle(CAR_POS.y, CAR_POS.z)
	if pitch >= 0x200:
		pitch -= 0x400
	camera.basis = Basis.from_euler(Vector3(pitch * TAU / 1024.0, 0.0, 0.0))
	viewport.add_child(camera)
	_root = Node3D.new()
	_root.position = Vector3(CAR_POS.x, CAR_POS.y, -CAR_POS.z) * ShapeMesh.SCALE
	viewport.add_child(_root)
	_body = MeshInstance3D.new()
	_root.add_child(_body)
	_wheels = MeshInstance3D.new()
	_wheels.mesh = _wheel_mesh
	_root.add_child(_wheels)
	_lines = MeshInstance3D.new()
	_root.add_child(_lines)
	screen.add_child(viewport)
	rect = TextureRect.new()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture = viewport.get_texture()
	rect.z_index = 1
	rect.visible = false
	screen.add_child(rect)
	layout(screen)


## set_projection's focal length: half * cos(a) / sin(a) with a = (deg << 11) / 360 >> 1 (integer maths).
static func _focal(deg: int, half: int) -> int:
	var a := ((deg << 11) / 360) >> 1
	return (half * BtoVm.cos_fast(a)) / BtoVm.sin_fast(a)


## The SubViewport's size and the camera for the window: rows 0-95 at the window's height; the car
## shaders draw x at 1.91878 / aspect (ShapeMesh.H_STRETCH), so the aspect is chosen to give
## projectiondata9 columns once the picture is stretched over the 320 columns.
func layout(screen: MenuScreen) -> void:
	var px := screen.pixel_size()
	var h := maxi(1, roundi(CLIP_ROWS * px.y))
	var aspect := 1.91878 * 160.0 / _fx
	viewport.size = Vector2i(maxi(1, roundi(h * aspect)), h)
	var top := float(CENTRE_ROW) / _fy
	var bottom := float(CENTRE_ROW - CLIP_ROWS) / _fy
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.set_frustum((top - bottom) * camera.near, Vector2(0.0, (top + bottom) * 0.5 * camera.near), camera.near, camera.far)
	# one original pixel thick: rows over CLIP_ROWS, columns over 320 of the stretched picture
	_meshes.set_car_line_div(Vector2(320.0 * viewport.size.y / viewport.size.x, CLIP_ROWS))
	rect.position = screen.to_screen(Vector2.ZERO)
	rect.size = Vector2(320.0 * px.x, CLIP_ROWS * px.y)


## The car to show (a new shape or paint rebuilds the meshes).
func set_car(shape: StuntsShape, paint: int) -> void:
	if shape == _shape and paint == _paint:
		return
	_shape = shape
	_paint = paint
	_body.mesh = _meshes.build_with_backlight(shape, paint, 0x2D)
	_lines.mesh = _meshes.build_lines(shape, paint)
	_facing = -1


## ts_rotvec.z = rotation (1/1024 turns), as track elements turn.
func set_rotation(rotation: int) -> void:
	_root.basis = Basis(Vector3.UP, -TAU * rotation / 1024.0)
	if _shape == null:
		return
	var facing := _meshes.wheel_facing(_shape, _root.global_transform, camera)
	if facing != _facing:
		_facing = facing
		_meshes.update_wheels(_wheel_mesh, _shape, _paint, facing)


func free_nodes() -> void:
	rect.queue_free()
	viewport.queue_free()
