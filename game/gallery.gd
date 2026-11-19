class_name Gallery
extends RefCounted
## Review gallery (debug only, Debug.ENABLED): `--gallery=DIR --track=tracks/gallery_empty.trk`
## writes DIR/shapes/NAME/VIEW.png (the shapes of GAME1/GAME2) and DIR/cars/ID/VIEW.png (every car, steering
## and brake lights) with the same camera set for every asset, relative to the asset's bounding sphere, so two
## runs can be compared. tools/gallery.py runs it and the track and sequence shots, and writes index.html.
## Windowed 1280x720 so the pictures do not depend on the monitor. Env (debug): GALLERY_ONLY=NAME (one shape or
## car), GALLERY_KIND=shapes|cars (only those), GALLERY_SHARD=I/N (assets I, I+N, I+2N, ... of each sorted
## list, I from 1), so N game processes can share a run.

const SIZE := Vector2i(1280, 720)
## Stage: an empty tile in the middle of the map.
const STAGE_TILE := 15.5

## Shapes nobody can judge on their own (crash pieces, clouds, hill and water fragments, flat blocks and thin lines).
const SKIP := ["exp0", "exp1", "exp2", "exp3", "cld1", "cld2", "cld3", "goup", "gouo", "goui", "lake", "lakc", "hig1", "hig2", "hig3", "high", "rdup", "zrdu", "zroa"]

## Camera set: [name, azimuth degrees (0 = camera south of the asset looking north, 90 = camera east), elevation degrees, distance in bounding radii].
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
## GALLERY_SHARD as [index from 0, count].
var _shard := [0, 1]


## Whether the asset at `index` of its sorted list is this process's share.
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
	await view.get_tree().process_frame
	await view.get_tree().process_frame
	var only := OS.get_environment("GALLERY_ONLY")  # debug: a car id or shape name limits the run
	var kind := OS.get_environment("GALLERY_KIND")
	var shard := OS.get_environment("GALLERY_SHARD").split("/")
	if shard.size() == 2 and shard[1].to_int() > 0:
		_shard = [shard[0].to_int() - 1, shard[1].to_int()]
	if kind != "cars":
		await _shapes(only)
	if kind != "shapes":
		await _cars(only)
	view.get_tree().quit()


func _stage() -> Vector3:
	return Vector3(STAGE_TILE * view.TILE, 0.0, -STAGE_TILE * view.TILE)


## Bounding sphere of a shape in Godot units: [center, radius].
func _bounds(shape: StuntsShape) -> Array:
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := Vector3(-1e9, -1e9, -1e9)
	for v in shape.verts:
		var p := Vector3(v.x, v.y, -v.z) * ShapeMesh.SCALE
		lo = lo.min(p)
		hi = hi.max(p)
	return [(lo + hi) * 0.5, maxf((hi - lo).length() * 0.5, 0.4)]


## Camera on the sphere around `center` for a VIEWS entry (azimuth 0 = south of it, looking north = -z in Godot).
func _aim(center: Vector3, radius: float, v: Array) -> void:
	var az := deg_to_rad(v[1])
	var el := deg_to_rad(v[2])
	var d: float = v[3] * radius
	var offset := Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)) * d
	var up := Vector3.UP if absf(v[2]) < 80.0 else Vector3(0, 0, -1)
	view.camera.look_at_from_position(center + offset, center, up)


func _shot(path: String) -> void:
	await view.get_tree().process_frame
	await view.get_tree().process_frame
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
				continue  # a camera below the ground sees only sky; only the lifted cars get an under view
			_aim(center, b[1], v)
			view.scenery.update_view_sectors(view.camera)
			await _shot("%s/shapes/%s/%s.png" % [out, shape_name, v[0]])
		# every other paint job from the near high three-quarter view
		for paint in range(1, mini(paints, 8)):
			node.mesh = view.track_meshes.get_mesh(shape_name, paint)
			view.scenery.placed[0].sector = -2
			for group in view.scenery.placed[0].groups:
				group[1].mesh = view.track_meshes.line_mesh(shape_name, paint, group[0])
			_aim(center, b[1], VIEWS[4])
			view.scenery.update_view_sectors(view.camera)
			await _shot("%s/shapes/%s/paint%d_near_3q_high_se.png" % [out, shape_name, paint])
		node.queue_free()
		await view.get_tree().process_frame


func _cars(only: String) -> void:
	var ids := StuntsData.car_ids(view.data_dir)
	view.camera.near = 0.1  # the car's line depth is pulled towards the camera; keep it from being clipped at close range
	var only_views := OS.get_environment("GALLERY_VIEWS")  # debug: a comma list of view names; only those, straight, no brake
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
		b[1] = 0.55  # a car is about a unit across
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
					# the car stands on the stage: its contact plane (6 units below the origin, moved by the ground offset) at y 0
					node.position = _stage() + Vector3(0, (6.0 - view.car_view.ground_offset) * ShapeMesh.SCALE + (1.5 if lifted else 0.0), 0)
					_aim(node.position + b[0], b[1], v)
					view.car_view.update_wheels(view.sim, view.camera)
					await _shot("%s/cars/%s/%s%s_%s.png" % [out, id, lock[0], "_brake" if brake else "", v[0]])
		node.queue_free()
		view.sim.wheels.sim = null  # no Race to break the CarSim <-> CarWheels cycle
