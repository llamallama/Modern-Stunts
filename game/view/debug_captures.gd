class_name DebugCaptures
extends RefCounted
## Debug captures of the track view (their flags exist only with Debug.ENABLED): fixed camera shots
## and the hill fly-around, saved as pictures for review.


## The picture after the scene has been drawn twice with the current camera.
static func picture(view: TrackView) -> Image:
	await view.get_tree().process_frame
	await view.get_tree().process_frame
	return view.get_viewport().get_texture().get_image()


## --cams="tile_x,height,tile_row,yaw,pitch[,roll];..." --out=DIR saves cam_NN.png per camera.
static func cams(view: TrackView, spec: String, out: String) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var list := spec.split(";")
	for i in list.size():
		var v := list[i].split_floats(",")
		view.free_camera.set_pose(Vector3(v[0] * TrackView.TILE, v[1], -v[2] * TrackView.TILE), v[3], v[4])
		if v.size() > 5:
			view.camera.rotation.z = v[5]  # optional roll
		(await picture(view)).save_png("%s/cam_%02d.png" % [out, i])


## --sequence=DIR: flies the camera around the map's hill in steps, saving a numbered frame at
## each step plus a contact sheet, to check the scene from many angles.
static func sequence(view: TrackView, dir: String) -> void:
	const TILE := TrackView.TILE
	DirAccess.make_dir_recursive_absolute(dir)
	var center := Vector3(9.5 * TILE, 4.0, -14.0 * TILE)
	var frames := 16
	var images: Array[Image] = []
	for i in frames:
		var t := float(i) / frames
		var angle := t * TAU
		var radius := (22.0 - 14.0 * absf(sin(t * PI))) * TILE
		var height := 6.0 + 30.0 * absf(sin(t * PI * 2.0))
		var pos := center + Vector3(sin(angle) * radius, height, cos(angle) * radius)
		view.camera.position = pos
		view.camera.look_at(center)
		var img: Image = await picture(view)
		img.save_png("%s/frame_%02d.png" % [dir, i])
		images.append(img)
	var cols := 4
	var cell := Vector2i(480, 270)
	var sheet := Image.create(cols * cell.x, ((frames + cols - 1) / cols) * cell.y, false, Image.FORMAT_RGB8)
	for i in frames:
		var small: Image = images[i].duplicate()
		small.resize(cell.x, cell.y, Image.INTERPOLATE_BILINEAR)
		small.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(small, Rect2i(Vector2i.ZERO, cell), Vector2i((i % cols) * cell.x, (i / cols) * cell.y))
	sheet.save_png("%s/sheet.png" % dir)
