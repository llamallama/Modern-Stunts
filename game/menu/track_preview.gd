class_name TrackPreview
extends RefCounted
## draw_track_preview (asmorig/seg003.asm): the track menu's picture of the whole track from a fixed
## eye south of it, through set_projection(40, 40, 320, 200). Into the window go the sky colour, the
## skyline strip sce3 (and sce4, at column 320, so outside) on the row where the track's far edge
## meets the ground, and the ground colour below; then, tile by tile, the terrain and the elements'
## low-detail shapes (ss_loShapePtr) with their hill supports and overlays. The shapes are drawn by
## TrackMesh in a SubViewport and shown as the window's 3D layer (Bitmap8.layer), so what the menu
## draws afterwards covers them as in the original. The original halves every position and vertex
## (select_cliprect_rotate's last argument) to stay in 16 bits; here the shapes stand at full size.
## Lines are drawn at the race's thickness (height / 864, the user's choice there).

## word_3C108, word_3C10A, word_3C10C: the eye. word_3C10E, word_3C110, word_3C112: where it looks.
const EYE := Vector3i(15360, 20200, -2800)
const TARGET := Vector3i(15360, 2800, 10960)
## unk_3C114: the track's far edge on the ground from the eye, halved; its row is the horizon.
const FAR_EDGE := Vector3i(0, -10100, 16760)
## set_projection(40, 40, 320, 200).
const HALF_ANGLE := 40
const ROWS := 200
const CENTRE_ROW := 100
## hillHeightConsts[1]: the elevated terrain's height.
const HILL_HEIGHT := 450
## The hill supports under an element on elevated terrain by its ss_multiTileFlag: game3dshapes +
## 0x3B2, 0x7D2, 0x7E8, 0x7FE.
const SUPPORTS := ["high", "hig1", "hig2", "hig3"]
## The elements (sest) whose four tiles' terrain is drawn with the terrain's ss_shapePtr.
const SPLIT_FIRST := 0x69
const SPLIT_LAST := 0x6C

var viewport: SubViewport
var camera: Camera3D
var _data: StuntsData
var _meshes: TrackMesh
var _root: Node3D
var _scenery: TrackScenery
var _pitch := 0
var _fx := 0
var _fy := 0


func _init(screen: MenuScreen, data: StuntsData) -> void:
	_data = data
	_meshes = ViewRegistry.renderer("track_mesh", data) as TrackMesh
	_fx = MenuCar._focal(HALF_ANGLE, 160)
	_fy = MenuCar._focal(HALF_ANGLE, CENTRE_ROW)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	viewport.add_child(env)
	# the eye looks north (heading 0), pitched by polarAngle(target.y - eye.y, polarRadius2D(dx, dz))
	var flat := BtoVm.polar_radius(TARGET.x - EYE.x, TARGET.z - EYE.z)
	_pitch = BtoVm.polar_angle(TARGET.y - EYE.y, flat)
	if _pitch >= 0x200:
		_pitch -= 0x400
	camera = Camera3D.new()
	camera.near = 1.0
	camera.far = 1000.0
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.position = Vector3(EYE.x, EYE.y, -EYE.z) * ShapeMesh.SCALE
	camera.basis = Basis.from_euler(Vector3(_pitch * TAU / 1024.0, 0.0, 0.0))
	viewport.add_child(camera)
	_root = Node3D.new()
	viewport.add_child(_root)
	screen.add_child(viewport)
	layout(screen)


## The SubViewport for the window: the 200 rows at the window's height; its aspect gives
## projectiondata9 columns once the picture is stretched over the 320 columns (see MenuCar.layout).
func layout(screen: MenuScreen) -> void:
	var px := screen.pixel_size()
	var h := maxi(1, roundi(ROWS * px.y))
	var aspect := 1.91878 * 160.0 / _fx
	var size := Vector2i(maxi(1, roundi(h * aspect)), h)
	if viewport.size != size:
		viewport.size = size
	var top := float(CENTRE_ROW) / _fy
	var bottom := float(CENTRE_ROW - ROWS) / _fy
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.set_frustum((top - bottom) * camera.near, Vector2(0.0, (top + bottom) * 0.5 * camera.near), camera.near, camera.far)
	# the race's line thickness on the stretched picture: 1/864 of the window's height both ways
	var shown := Vector2(320.0 * px.x, ROWS * px.y)
	_meshes.set_line_div(Vector2(864.0 * size.y * shown.x / (size.x * shown.y), 864.0))


func texture() -> Texture2D:
	return viewport.get_texture()


## draw_track_preview into `wnd` (its clip rectangle the whole window, as run_tracks_menu sets it):
## the sky, skyline and ground, then the track's shapes as the 3D layer.
func draw(wnd: Bitmap8, track: Track, data_dir: String) -> void:
	var sky := MaterialColors.PALETTE_INDEX[17]  # skybox_sky_color
	var ground := MaterialColors.PALETTE_INDEX[16]  # skybox_grd_color
	var strips := _strips(data_dir, track.skybox)
	var proj := {"fx": _fx, "fy": _fy, "cx": 160, "cy": CENTRE_ROW}
	var edge := Horizon.to_point(Horizon.level_matrix_apply(Vector3(FAR_EDGE), _pitch, 0), proj)
	var horizon := maxi(0, int(edge.y))
	if not strips.is_empty():
		var lowest := mini(mini(strips[0].height, strips[1].height), mini(strips[2].height, strips[3].height))
		wnd.set_clip(0, 320, 0, horizon - lowest)
		wnd.clear(sky)
		wnd.set_clip(0, 320, 0, 100)
		wnd.put_at(strips[2], 0, horizon - strips[2].height)
		wnd.put_at(strips[3], 320, horizon - strips[3].height)
	wnd.set_clip(0, 320, horizon, 200)
	wnd.clear(ground)
	wnd.set_clip(0, 320, 0, 200)
	_build(track)
	wnd.show_layer(0, 0, 320, 200)


## load_skybox's strips scen, sce2, sce3, sce4 of the track's scenery file (empty if missing).
static func _strips(data_dir: String, skybox: int) -> Array[StuntsSprite]:
	var out: Array[StuntsSprite] = []
	var index := skybox & 7
	if index >= Horizon.NAMES.size():
		return out
	var res := ResFile.load_file(data_dir.path_join(Horizon.NAMES[index] + ".PVS"))
	if res == null:
		return out
	for id in Horizon.STRIPS:
		if not res.chunks.has(id):
			out.clear()
			return out
		out.append(StuntsSprite.parse(res.chunks[id]))
	return out


## The tiles' shapes, as the loops of draw_track_preview pick them.
func _build(track: Track) -> void:
	for child in _root.get_children():
		child.queue_free()
	_scenery = TrackScenery.new(_root)
	_scenery.setup(track, _meshes)
	var vm := BtoVm.new()
	for row in Track.SIZE:
		for col in Track.SIZE:
			var element := _scenery.item_at(col, row)
			var terrain := _scenery.terrain_at(col, row)
			if element != 0 and terrain >= 7 and terrain <= 10:
				element = vm.substitute_hill_road(terrain, element) & 0xFF
				terrain = 0
			if element >= TrackScenery.FILLER_MIN:
				continue
			var height := 0
			if terrain == 6:
				height = HILL_HEIGHT
				if element != 0:
					terrain = 0
			elif element >= SPLIT_FIRST and element <= SPLIT_LAST:
				# the four tiles' terrain (this one, east, south, south-east) with ss_shapePtr, on the ground
				for k in 4:
					var c := col + (k & 1)
					var r := row - (k >> 1)
					if c >= Track.SIZE or r < 0:
						continue
					var t := _scenery.terrain_at(c, r)
					if t != 0 and t < TrackObjects.TERRAIN.size():
						_place(TrackObjects.TERRAIN[t][0], 0, TrackObjects.TERRAIN[t][1], (c << 10) + 0x200, (r << 10) + 0x200, 0)
				terrain = 0
			if terrain != 0 and terrain < TrackObjects.TERRAIN.size():
				# sceneshapes2's ss_loShapePtr: the same shapes as ss_shapePtr for every terrain
				_place(TrackObjects.TERRAIN[terrain][0], 0, TrackObjects.TERRAIN[terrain][1], (col << 10) + 0x200, (row << 10) + 0x200, height)
			if element == 0 or element >= TrackObjects.TABLE.size():
				continue
			var obj: Array = TrackObjects.TABLE[element]
			var span: int = obj[4]
			var z := row << 10 if span & 1 else (row << 10) + 0x200  # trackpos / trackcenterpos
			var x := (col + 1) << 10 if span & 2 else (col << 10) + 0x200  # trackpos2[col + 1] / trackcenterpos2
			if height != 0:
				_place(SUPPORTS[span & 3], 0, 0, x, z, height)
			var overlay: int = obj[2]
			if overlay != 0:
				# the overlay's low-detail shape, turned as the element, in the overlay's paint
				var lo := ""
				var paint := 0
				if overlay < TrackObjects.TABLE.size():
					lo = TrackObjects.TABLE[overlay][6]
					paint = maxi(TrackObjects.TABLE[overlay][3], 0)
				elif overlay - TrackObjects.TABLE.size() < TrackObjects.TERRAIN.size():
					lo = TrackObjects.TERRAIN[overlay - TrackObjects.TABLE.size()][0]
				if lo != "":
					_place(lo, paint, obj[1], x, z, height)
			if obj[6] != "":
				_place(obj[6], maxi(obj[3], 0), obj[1], x, z, height)
	_scenery.update_view_sectors(camera)


## transformed_shape_op for one shape at (x, height, z) in world units: a paint past the shape's
## paints is paint 0; ts_unk 0x400 of the halved positions is 0x800 at full size.
func _place(shape_name: String, paint: int, rotation: int, x: int, z: int, height: int) -> void:
	var shape: StuntsShape = _data.shapes.get(shape_name)
	if shape == null:
		return
	if paint >= shape.num_paints:
		paint = 0
	_scenery.place(shape_name, paint, rotation, x / 1024.0, z / 1024.0, height, false, 0x800)


func free_nodes() -> void:
	viewport.queue_free()
