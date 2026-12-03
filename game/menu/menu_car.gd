class_name MenuCar
extends RefCounted
## run_car_menu's turning car: car0 at carmenu_carpos, turned by ts_rotvec.z,
## seen with set_projection(36, 17, 320, 100), clipped to rows 0-95.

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
var _host: PluginHost
var _palette := PackedColorArray()
## Plugin nodes in the car's world, and the plugins' Control behind the car;
## both made the first time a plugin's car_menu_frame runs.
var _plugin_root: FrameRoot
var _overlay: Control


func _init(screen: MenuScreen, data: StuntsData, host: PluginHost = null) -> void:
	_host = host
	_palette = data.palette
	_meshes = ViewRegistry.renderer("shape_mesh", data) as ShapeMesh
	if ViewRegistry.current != null:
		ViewRegistry.current.shading_changed.connect(_apply_shading)
		_apply_shading()
	_fx = focal(36, 160)
	_fy = focal(17, CENTRE_ROW)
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
	ViewRegistry.put_on_layer(_root, ViewRegistry.LAYER_CAR)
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


## set_projection's focal length, half * cot(a), a = ((deg << 11) / 360) >> 1.
static func focal(deg: int, half: int) -> int:
	var a := ((deg << 11) / 360) >> 1
	return (half * BtoVm.cos_fast(a)) / BtoVm.sin_fast(a)


## Fits `viewport` and `camera` to `rows` of the picture; false if they fit.
## The aspect undoes the car shaders' x stretch (ShapeMesh.H_STRETCH).
static func fit_view(viewport: SubViewport, camera: Camera3D, px: Vector2, rows: int, fx: int, fy: int, centre_row: int) -> bool:
	var h := maxi(1, roundi(rows * px.y))
	var aspect := ShapeMesh.STRETCH * 160.0 / fx
	var size := Vector2i(maxi(1, roundi(h * aspect)), h)
	if viewport.size == size and camera.projection == Camera3D.PROJECTION_FRUSTUM:
		return false
	viewport.size = size
	var top := float(centre_row) / fy
	var bottom := float(centre_row - rows) / fy
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.set_frustum((top - bottom) * camera.near, Vector2(0.0, (top + bottom) * 0.5 * camera.near), camera.near, camera.far)
	return true


## A menu view's update mode: every frame while a plugin replaces one of
## `entries` (its renderer may animate), else once per redraw.
static func update_mode_for(entries: Array[String]) -> SubViewport.UpdateMode:
	var reg := ViewRegistry.current
	for entry in entries:
		if reg != null and reg.replaced(entry):
			return SubViewport.UPDATE_ALWAYS
	return SubViewport.UPDATE_ONCE


## The view drawn again once, unless it is drawn every frame.
static func redraw(viewport: SubViewport) -> void:
	if viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Rows 0-95 at window height, then the car's picture over them.
func layout(screen: MenuScreen) -> void:
	var px := screen.pixel_size()
	if fit_view(viewport, camera, px, CLIP_ROWS, _fx, _fy, CENTRE_ROW):
		# lines one original pixel thick in the stretched 320 x CLIP_ROWS picture
		_meshes.set_car_line_div(Vector2(320.0 * viewport.size.y / viewport.size.x, CLIP_ROWS))
	rect.position = screen.to_screen(Vector2.ZERO)
	rect.size = Vector2(320.0 * px.x, CLIP_ROWS * px.y)
	if _overlay != null:
		_overlay.position = rect.position
		_overlay.size = rect.size


## The car to show (a new shape or paint rebuilds the meshes).
func set_car(shape: StuntsShape, paint: int) -> void:
	if shape == _shape and paint == _paint:
		return
	_shape = shape
	_paint = paint
	_body.mesh = _meshes.build_with_backlight(shape, paint, CarMenu.BACKLIGHTS)
	_lines.mesh = _meshes.build_lines(shape, paint)
	_wheel_mesh.clear_surfaces()  # update_wheels repaints an empty mesh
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
	if _host != null and _host.joined("car_menu_frame"):
		_host.call_hook("car_menu_frame", [_frame()])


## The car_menu_frame hook's read-only frame.
func _frame() -> Dictionary:
	if _plugin_root == null:
		_overlay = Control.new()
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.z_index = rect.z_index
		_overlay.position = rect.position
		_overlay.size = rect.size
		rect.add_sibling(_overlay)
		# behind the car's picture: same z, earlier in the tree
		rect.get_parent().move_child(_overlay, rect.get_index())
		_plugin_root = FrameRoot.new(_overlay)
		viewport.add_child(_plugin_root)
	var frame := {"root": _plugin_root, "camera": camera, "car": _root, "seat": ViewRegistry.MENU_VIEW, "palette": _palette}
	frame.make_read_only()
	return frame


## The plugins' shading stage on the car (ViewRegistry.shading).
func _apply_shading() -> void:
	_meshes.set_shading(ViewRegistry.current.shading, ViewRegistry.MENU_VIEW)


func free_nodes() -> void:
	if ViewRegistry.current != null and ViewRegistry.current.shading_changed.is_connected(_apply_shading):
		ViewRegistry.current.shading_changed.disconnect(_apply_shading)
	if _overlay != null:
		_overlay.queue_free()
	rect.queue_free()
	viewport.queue_free()
