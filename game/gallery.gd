class_name Gallery
extends RefCounted
## --gallery=DIR (debug): DIR/shapes/NAME/VIEW.png and DIR/cars/ID/VIEW.png from
## one camera set per bounding sphere, and DIR/ground_sky.txt with the two
## background colours, for tools/gallery.py; see docs/flags.md.

const SIZE := Vector2i(1280, 720)
## An empty tile in the middle of the map.
const STAGE_TILE := 15.5

## Shapes nobody can judge alone: crash pieces, clouds, fragments, flat blocks.
const SKIP := ["exp0", "exp1", "exp2", "exp3", "cld1", "cld2", "cld3", "goup", "gouo", "goui", "lake", "lakc", "hig1", "hig2", "hig3", "high", "rdup", "zrdu", "zroa"]

## [name, azimuth (0 south of the asset looking north, 90 east), elevation,
## distance in bounding radii], in degrees.
const VIEWS := [
	["near_south", 0.0, 15.0, 1.8],
	["near_east", 90.0, 15.0, 1.8],
	["near_north", 180.0, 15.0, 1.8],
	["near_west", 270.0, 15.0, 1.8],
	["front_right_45", 135.0, 15.0, 1.45],
	["front_left_45", 225.0, 15.0, 1.45],
	["rear_right_45", 45.0, 15.0, 1.45],
	["rear_left_45", 315.0, 15.0, 1.45],
	["front_right_28", 152.0, 15.0, 1.45],
	["front_left_28", 208.0, 15.0, 1.45],
	["rear_right_28", 28.0, 15.0, 1.45],
	["rear_left_28", 332.0, 15.0, 1.45],
	["near_3q_high_se", 45.0, 40.0, 1.8],
	["near_3q_high_nw", 225.0, 40.0, 1.8],
	["top", 0.0, 89.0, 2.4],
	["under_3q_sw", 315.0, -30.0, 1.8],
	["far_3q_se", 45.0, 25.0, 5.0],
	["far_3q_nw", 225.0, 25.0, 5.0],
]

var view: TrackView
var out := ""
## GALLERY_SHARD I/N as [I - 1, N].
var _shard := [0, 1]


func _mine(index: int) -> bool:
	return index % _shard[1] == _shard[0]


func run(track_view: TrackView, dir: String) -> void:
	view = track_view
	out = dir
	var window: Window = view.get_window()
	window.mode = Window.MODE_WINDOWED
	window.size = SIZE
	view._scripted = true
	view.free_camera.help.visible = false
	await DebugCaptures.wait_for_size(view, SIZE)
	_write_background_colours()
	var only := OS.get_environment("GALLERY_ONLY")
	var kind := OS.get_environment("GALLERY_KIND")
	var shard := OS.get_environment("GALLERY_SHARD").split("/")
	if shard.size() == 2 and shard[1].to_int() > 0:
		_shard = [shard[0].to_int() - 1, shard[1].to_int()]
		if _shard[0] < 0 or _shard[0] >= _shard[1]:
			push_error("GALLERY_SHARD must be I/N with I from 1 to N.")
			view.get_tree().quit(1)
			return
	if kind != "cars":
		await _shapes(only)
	if kind != "shapes":
		await _cars(only)
	view.get_tree().quit()


## The ground's and the sky's colours as hex, for the tool that prunes pictures.
func _write_background_colours() -> void:
	var palette := view.data.palette
	var ground := palette[MaterialColors.PALETTE_INDEX[MaterialColors.GROUND]]
	var sky := palette[MaterialColors.PALETTE_INDEX[MaterialColors.SKY]]
	DirAccess.make_dir_recursive_absolute(out)
	var file := FileAccess.open(out.path_join("ground_sky.txt"), FileAccess.WRITE)
	file.store_line("%s %s" % [ground.to_html(false), sky.to_html(false)])


func _view(view_name: String) -> Array:
	for v in VIEWS:
		if v[0] == view_name:
			return v
	push_error("No gallery view called %s." % view_name)
	return VIEWS[0]


func _stage() -> Vector3:
	return Vector3(STAGE_TILE * view.TILE, 0.0, -STAGE_TILE * view.TILE)


## [center, radius] in Godot units.
func _bounds(shape: StuntsShape) -> Array:
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := Vector3(-1e9, -1e9, -1e9)
	for v in shape.verts:
		var p := Vector3(v.x, v.y, -v.z) * ShapeMesh.SCALE
		lo = lo.min(p)
		hi = hi.max(p)
	return [(lo + hi) * 0.5, maxf((hi - lo).length() * 0.5, 0.4)]


## Azimuth 0 looks north, -z in Godot.
func _aim(center: Vector3, radius: float, v: Array) -> void:
	var az := deg_to_rad(v[1])
	var el := deg_to_rad(v[2])
	var d: float = v[3] * radius
	var offset := Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)) * d
	var up := Vector3.UP if absf(v[2]) < 80.0 else Vector3(0, 0, -1)
	view.camera.look_at_from_position(center + offset, center, up)


func _shot(path: String) -> void:
	await NextFrame.of(view.get_tree())
	await NextFrame.of(view.get_tree())  # the new camera is drawn
	await DebugCaptures.wait_for_size(view, SIZE)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	view.get_viewport().get_texture().get_image().save_png(path)


func _shapes(only: String) -> void:
	var names: Array = view.data.shapes.keys()
	names.sort()
	for i in names.size():
		var shape_name: String = names[i]
		if (only != "" and only != shape_name) or shape_name in SKIP or not _mine(i):
			continue
		var shape: StuntsShape = view.data.shapes[shape_name]
		var paints := maxi(shape.num_paints, 1)
		view.scenery.placed.clear()
		var node: MeshInstance3D = view.scenery.place(shape_name, 0, 0, STAGE_TILE, STAGE_TILE, 0.0)
		if node == null:
			continue
		var b := _bounds(shape)
		var center: Vector3 = _stage() + b[0]
		for v in VIEWS:
			if v[2] < 0.0:
				continue  # below the ground: only lifted cars get an under view
			_aim(center, b[1], v)
			view.scenery.update_view_sectors(view.camera)
			await _shot("%s/shapes/%s/%s.png" % [out, shape_name, v[0]])
		# the other paint jobs from the near high three-quarter view
		for paint in range(1, mini(paints, 8)):
			node.mesh = view.track_meshes.get_mesh(shape_name, paint)
			view.scenery.placed[0].sector = -2
			for group in view.scenery.placed[0].groups:
				group[1].mesh = view.track_meshes.line_mesh(shape_name, paint, group[0])
			_aim(center, b[1], _view("near_3q_high_se"))
			view.scenery.update_view_sectors(view.camera)
			await _shot("%s/shapes/%s/paint%d_near_3q_high_se.png" % [out, shape_name, paint])
		node.queue_free()
		await NextFrame.of(view.get_tree())


func _cars(only: String) -> void:
	var ids := StuntsData.car_ids(view.data_dir)
	view.camera.near = 0.1  # line depth is pulled towards the camera: not clipped up close
	var only_views := OS.get_environment("GALLERY_VIEWS")  # view names: only those, straight, no brake
	for i in ids.size():
		var id: String = ids[i]
		if (only != "" and only != id) or not _mine(i):
			continue
		var shape := StuntsData.load_car_shape(StuntsData.car_dir(view.data_dir, id), id)
		var car := CarData.load_car(StuntsData.car_dir(view.data_dir, id), id)
		if shape == null or car == null:
			continue
		view.sim = CarSim.new(car)
		view.car_view.setup(view, shape, view.meshes)
		var node := view.car_view.node
		var b := _bounds(shape)
		b[1] = 0.55
		for lock in [["straight", 0], ["lock_right", 240], ["lock_left", -240]]:
			for brake in [false, true]:
				if lock[1] != 0 and brake:
					continue
				view.sim.steering_angle = lock[1]
				view.sim.is_braking = brake
				for v in VIEWS:
					if only_views != "" and (lock[1] != 0 or brake or not v[0] in only_views.split(",")):
						continue
					if lock[1] != 0 and not v[0] in ["near_south", "near_north", "top", "near_3q_high_se"]:
						continue
					var lifted: bool = v[2] < 0.0
					# its contact plane (6 below the origin plus ground offset) at y 0
					node.position = _stage() + Vector3(0, (6.0 - view.car_view.ground_offset) * ShapeMesh.SCALE + (1.5 if lifted else 0.0), 0)
					_aim(node.position + b[0], b[1], v)
					view.car_view.update_wheels(view.sim, view.camera)
					await _shot("%s/cars/%s/%s%s_%s.png" % [out, id, lock[0], "_brake" if brake else "", v[0]])
		node.queue_free()
		view.sim.release()
