class_name DebugCaptures
extends RefCounted
## Debug captures of the track view: --cams shots and the --sequence fly-around.


const SIZE_WAIT_FRAMES := 600


## Waits until the viewport has the size asked for. If it never does, the
## game logs an error and quits with 1.
static func wait_for_size(view: Node, size: Vector2i) -> void:
	var tree := view.get_tree()
	for _frame in SIZE_WAIT_FRAMES:
		if Vector2i(view.get_viewport().get_visible_rect().size) == size:
			return
		await NextFrame.of(tree)
	push_error("The window never reached %s." % size)
	tree.quit(1)


## Drawn twice first, so the new camera shows.
static func picture(view: TrackView) -> Image:
	await NextFrame.of(view.get_tree())
	await NextFrame.of(view.get_tree())
	return view.get_viewport().get_texture().get_image()


## --cams="tile_x,height,tile_row,yaw,pitch[,roll];..." --out=DIR
static func cams(view: TrackView, spec: String, out: String, size: Vector2i) -> void:
	if size != Vector2i.ZERO:
		await wait_for_size(view, size)
	DirAccess.make_dir_recursive_absolute(out)
	var list := spec.split(";")
	for i in list.size():
		var v := list[i].split_floats(",")
		if v.size() < 5:
			continue
		view.free_camera.set_pose(Vector3(v[0] * TrackView.TILE, v[1], -v[2] * TrackView.TILE), v[3], v[4])
		if v.size() > 5:
			view.camera.rotation.z = v[5]
		(await picture(view)).save_png("%s/cam_%02d.png" % [out, i])


## --sequence=DIR: 16 frames around the map's hill, plus a contact sheet.
static func sequence(view: TrackView, dir: String, size: Vector2i) -> void:
	if size != Vector2i.ZERO:
		await wait_for_size(view, size)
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
