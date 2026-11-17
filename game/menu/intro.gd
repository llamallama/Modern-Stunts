class_name Intro
extends RefCounted
## What run_intro_looped (asmorig/seg000.asm) shows after the title pictures when no key was pressed:
## the 3D intro (setup_intro and intro_op, asmorig/seg003.asm) and then the credits
## (load_intro_resources). `run` returns 1 when a key ended either, else 0.
##
## The 3D intro: TITLE.P3S's "log2" (after 11 seconds "logo") at the centre of init_plantrak's loop
## and its "brav" at the computer driver's car (IntroDrive), through set_projection(40, 40, 320, 200)
## and select_cliprect_rotate(0, pitch, yaw); under them 100 random points, one pixel each, coloured
## 1 to 15 in turn (intro_colorvalue), where they lie more than 200 units ahead. Each pass of the loop
## runs the ticks the timer has given (100 / framespersec hundredths each) and draws when one ran;
## 23 seconds or a key end it. The shapes are drawn at the window's resolution in a SubViewport shown as
## the picture's 3D layer (as TrackPreview): the logo by TrackMesh (a shape of layered polygons like
## the track's), the car by ShapeMesh; lines at the race's thickness. The points are the 320x200
## picture's pixels, at the original's integer positions.

## setup_intro's star field: 100 points.
const STARS := 100
## set_projection(40, 40, 320, 200).
const HALF_ANGLE := 40
const ROWS := 200
const CENTRE_ROW := 100
## intro_op: points nearer than this (vz) are not drawn.
const STAR_NEAR := 0xC8
## word_407CC: intro_colorvalue goes back to 1 here.
const STAR_COLOURS := 16
## intro_draw_text's colours (word_407D4 ... word_407EA): names, "Created by:", "Design:",
## "Programming:" and "Technical Support:", "Art:", "Music & Sound Fx:"; each a colour and its shadow.
const NAME_COLOURS := [15, 8]
const CRE_COLOURS := [11, 3]
const DES_COLOURS := [12, 4]
const PRO_COLOURS := [9, 1]
const ART_COLOURS := [10, 2]
const MUS_COLOURS := [13, 5]
## load_intro_resources' texts: [resource, x, y, colours]; an id of three letters is a text resource
## ("e" + id), four letters a chunk of CRED.RES.
const CREDITS := [
	["cre", 0x78, 0x00, CRE_COLOURS], ["gds0", 0x3C, 0x0C, NAME_COLOURS], ["gds1", 0x68, 0x14, NAME_COLOURS],
	["des", 0x14, 0x20, DES_COLOURS], ["gdon", 0x14, 0x2C, NAME_COLOURS], ["gkev", 0x14, 0x34, NAME_COLOURS],
	["gbra", 0x14, 0x3C, NAME_COLOURS], ["grob", 0x14, 0x44, NAME_COLOURS], ["gsta", 0x14, 0x4C, NAME_COLOURS],
	["mus", 0x14, 0x5C, MUS_COLOURS], ["gmsy", 0x14, 0x68, NAME_COLOURS], ["gkri", 0x14, 0x70, NAME_COLOURS],
	["gbri", 0x14, 0x78, NAME_COLOURS],
	["pro", 0xAC, 0x20, PRO_COLOURS], ["gkev", 0xAC, 0x2C, NAME_COLOURS], ["opr", 0xAC, 0x38, PRO_COLOURS],
	["gbra", 0xAC, 0x40, NAME_COLOURS], ["gric", 0xAC, 0x48, NAME_COLOURS], ["art", 0xAC, 0x54, ART_COLOURS],
	["gmsm", 0xAC, 0x60, NAME_COLOURS], ["gdav", 0xAC, 0x68, NAME_COLOURS], ["gnic", 0xAC, 0x70, NAME_COLOURS],
	["gkev", 0xAC, 0x78, NAME_COLOURS],
]
## The arrow's frames of SDCRED (locate_many_resources' "arowarrwarw1...arw8type").
const ARROW_FRAMES := ["arw1", "arw2", "arw3", "arw4", "arw5", "arw6", "arw7", "arw8"]

## intro_colorvalue (kept from one intro to the next, as the original's global).
static var _star_colour := 1
## g_kevinrandom_seed for the star field.
static var _random: Debris

var menus: Menus
var screen: MenuScreen
var viewport: SubViewport
var camera: Camera3D
var _fx := 0
var _fy := 0
var _logo: MeshInstance3D
var _logo_mesh: ArrayMesh
var _logo2_mesh: ArrayMesh
var _car: MeshInstance3D
var _car_wheels: MeshInstance3D
var _car_lines: MeshInstance3D
var _wheel_mesh := ArrayMesh.new()
var _wheel_facing := -1
var _brav: StuntsShape
var _paint := 0
var _shape_meshes: ShapeMesh
var _track_meshes: TrackMesh


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> int:
	if await run_3d(config):
		return 1
	return 1 if await run_credits() else 0


## setup_intro: true when a key ended it.
func run_3d(config: Dictionary) -> bool:
	var dir := screen.data_dir
	var title := ResFile.load_file(dir.path_join("TITLE.P3S"))
	var pre := ResFile.load_file(dir.path_join("GAME.PRE"))
	var carcoun := CarData.load_car(dir, "COUN")
	if title == null or pre == null or carcoun == null or not (title.chunks.has("logo") and title.chunks.has("log2") and title.chunks.has("brav")):
		return false
	if _random == null:
		_random = Debris.new()
	var stars: Array[Vector3i] = []
	for i in STARS:
		var x := _s16((_random.random() << 7) - 0x4000)
		var y := _s16(-((_random.random() << 7) - 0x1388))
		var z := _s16((_random.random() << 7) - 0x4000)
		stars.append(Vector3i(x, y, z))
	var track := _load_track(config)
	var drive := IntroDrive.new(TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"]), carcoun)
	_build_view(title)
	screen.set_scene(viewport.get_texture())
	var wnd := Bitmap8.new()
	var pressed := false
	var due := true  # var_2A2
	var timer := 0  # word_44DCC
	var step := 100 / drive.state.fps  # word_4499C
	screen.timer_get_delta()
	while true:
		var delta := screen.timer_get_delta()
		timer += delta
		while timer > step:
			timer -= step
			drive.step()
			due = true
		if due:
			due = false
			_draw(wnd, drive, stars)
			screen.video.copy_from(wnd)  # sprite_putimage
		if screen.input_checking(delta) != 0:
			pressed = true
			break
		if 23 * drive.state.fps <= drive.ticks:
			break
		await screen.frame()
	return pressed


## intro_op: the window cleared, the points drawn, then the shapes over them.
func _draw(wnd: Bitmap8, drive: IntroDrive, stars: Array[Vector3i]) -> void:
	var v := drive.view()
	var eye: Vector3i = v.eye
	wnd.reset_clip()
	wnd.layer = PackedByteArray()
	wnd.clear(0)
	var to_eye := Mat14.rot_zxy(0, v.pitch, v.yaw, 1)  # mat_temp
	var proj := {"fx": _fx, "fy": _fy, "cx": 160, "cy": CENTRE_ROW}
	for s in stars:
		var r := Mat14.mul_vector(Vector3i(_s16(s.x - eye.x), _s16(s.y - eye.y), _s16(s.z - eye.z)), to_eye)
		if r.z <= STAR_NEAR:
			continue
		var p := Horizon.to_point(Vector3(r), proj)
		wnd.fill(int(p.x), int(p.y), 1, 1, _star_colour)  # putpixel_single_maybe
		_star_colour += 1
		if _star_colour == STAR_COLOURS:
			_star_colour = 1
	wnd.show_layer(0, 0, 320, ROWS)
	layout()
	var pitch: int = v.pitch
	if pitch >= 0x200:
		pitch -= 0x400
	camera.basis = Basis.from_euler(Vector3(pitch * CarWheels.UNIT, int(v.yaw) * CarWheels.UNIT, 0.0), EULER_ORDER_YXZ)
	camera.position = Vector3(eye.x, eye.y, -eye.z) * ShapeMesh.SCALE
	_logo.mesh = _logo_mesh if drive.second_logo else _logo2_mesh
	_car.visible = v.car
	if v.car:
		var at := drive.car_position()
		_car.position = Vector3(at.x, at.y, -at.z) * ShapeMesh.SCALE
		_car.basis = Basis(Vector3.UP, -drive.car.heading_units * CarWheels.UNIT)  # ts_rotvec.z = -car_rotate.vx
		var facing := _shape_meshes.wheel_facing(_brav, _car.global_transform, camera)
		if facing != _wheel_facing:
			_wheel_facing = facing
			_shape_meshes.update_wheels(_wheel_mesh, _brav, _paint, facing)


## The SubViewport, its camera and the three shapes.
func _build_view(title: ResFile) -> void:
	var data := StuntsData.new()
	data.palette = screen.palette
	for id in ["logo", "log2", "brav"]:
		data.shapes[id] = StuntsShape.parse(title.chunks[id])
	_brav = data.shapes["brav"]
	_shape_meshes = ViewRegistry.renderer("shape_mesh", data) as ShapeMesh
	_track_meshes = ViewRegistry.renderer("track_mesh", data) as TrackMesh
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
	camera = Camera3D.new()
	camera.near = 0.1  # the eye rides 20 units above the road, which shows from 24 units ahead
	camera.far = 1500.0
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	viewport.add_child(camera)
	_logo = MeshInstance3D.new()
	_logo.position = Vector3(IntroDrive.LOGO.x, IntroDrive.LOGO.y, -IntroDrive.LOGO.z) * ShapeMesh.SCALE
	_logo_mesh = _track_meshes.get_mesh("logo", 0)
	_logo2_mesh = _track_meshes.get_mesh("log2", 0)
	viewport.add_child(_logo)
	# ts_material 0; the back lights (material 0x2D) in backlights_paint_override as the last screen left it
	_paint = 0
	_car = MeshInstance3D.new()
	_car.mesh = _shape_meshes.build_with_backlight(_brav, _paint, menus.game.backlights)
	viewport.add_child(_car)
	_car_wheels = MeshInstance3D.new()
	_car_wheels.mesh = _wheel_mesh
	_car.add_child(_car_wheels)
	_car_lines = MeshInstance3D.new()
	_car_lines.mesh = _shape_meshes.build_lines(_brav, _paint)
	_car.add_child(_car_lines)
	screen.add_child(viewport)
	layout()


## The viewport for the window (see TrackPreview.layout): the 200 rows at the window's height, the
## aspect that gives projectiondata9 columns over the 320, lines 1/864 of the window's height.
func layout() -> void:
	var px := screen.pixel_size()
	var h := maxi(1, roundi(ROWS * px.y))
	var aspect := 1.91878 * 160.0 / _fx
	var size := Vector2i(maxi(1, roundi(h * aspect)), h)
	if viewport.size == size:
		return
	viewport.size = size
	var top := float(CENTRE_ROW) / _fy
	var bottom := float(CENTRE_ROW - ROWS) / _fy
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.set_frustum((top - bottom) * camera.near, Vector2(0.0, (top + bottom) * 0.5 * camera.near), camera.near, camera.far)
	var shown := Vector2(320.0 * px.x, ROWS * px.y)
	var div := Vector2(864.0 * size.y * shown.x / (size.x * shown.y), 864.0)
	_track_meshes.set_line_div(div)
	_shape_meshes.set_car_line_div(div)


## run_intro_looped's part after setup_intro, then load_intro_resources: a black window dissolved
## over the 3D picture; CRED.RES's texts dissolved in; SDCRED's "arrw" sliding in from column 330 two
## columns a hundredth of a second, to its own column; "arw1" to "arw8" each for 5 hundredths below
## row arow.pos_y; then "arow" and "type" there, dissolved in, for 500 hundredths. True when a key
## ended it.
func run_credits() -> bool:
	var wnd := Bitmap8.new()
	await screen.blit_to_video(wnd, 0)  # its key is not looked at
	screen.set_scene(null)
	free_nodes()
	var dir := screen.data_dir
	var cred := ResFile.load_file(dir.path_join("CRED.RES"))
	var shapes := load_shape2d(dir, "sdcred")
	if cred == null or not shapes.has("arrw") or not shapes.has("arow") or not shapes.has("type"):
		return false
	for id in ARROW_FRAMES:
		if not shapes.has(id):
			return false
	var arow: StuntsSprite = shapes["arow"]
	var arrw: StuntsSprite = shapes["arrw"]
	menus.waitflag = 0x96
	wnd.clear(0)
	for entry in CREDITS:
		var id: String = entry[0]
		var s := Menus.text(cred, id) if id.length() == 3 else (cred.chunks.get(id, PackedByteArray()) as PackedByteArray).get_string_from_ascii()
		Menus.draw_shadowed(wnd, screen.font, s, entry[1], entry[2], entry[3][0], entry[3][1])
	await screen.blit_to_video(wnd, -1)  # its key is not looked at
	# the slide, drawn on the screen (sprite_copy_2_to_1_2): the arrow at x, black 32 columns right of it
	var video := screen.video
	video.reset_clip()
	var pressed := 0  # var_46
	screen.timer_get_delta()
	var x := 0x14A
	while true:
		var d := screen.timer_get_delta()
		x -= d * 2
		if arrw.pos_x > x:
			break
		video.put_at(arrw, x, arrw.pos_y)
		video.fill(arrw.width + x, arrw.pos_y, 0x20, arrw.height, 0)
		pressed = screen.input_checking(d)
		if pressed != 0:
			break
		await screen.frame()
	# the frames, each drawn in the window below arow's row and copied from there to the screen
	var row := arow.pos_y
	var shown := 0  # var_36
	var waited := 0  # si
	var frame := 0
	while frame < ARROW_FRAMES.size() and pressed == 0:
		wnd.set_clip(0, 320, row, 200)
		wnd.clear(0)
		wnd.put_shape(shapes[ARROW_FRAMES[frame]])
		_copy_rows(video, wnd, row)
		shown += 5
		while shown > waited:
			await screen.frame()
			var d := screen.timer_get_delta()
			pressed = screen.input_checking(d)
			waited += d
		frame += 1
	# sprite_clear_shape: the screen into the window; below the row "arow" and "type", dissolved in
	wnd.copy_from(video)
	wnd.set_clip(0, 320, row, 200)
	wnd.clear(0)
	wnd.put_shape(arow)
	wnd.put_shape(shapes["type"])
	if await screen.blit_to_video(wnd, 0) != 0:
		return true
	return await screen.input_repeat_check(500) != 0


## sprite_putimage of the window with the clip rectangle (0, 320, top, 200): its rows from `top` on.
static func _copy_rows(dst: Bitmap8, src: Bitmap8, top: int) -> void:
	for i in range(top * src.width, src.pixels.size()):
		dst.pixels[i] = src.pixels[i]
		if not dst.layer.is_empty():
			dst.layer[i] = 0


## file_load_shape2d (c/shape2d.c): the 2D shapes of `name` by chunk id, from the first of NAME.PVS
## and NAME.PES the game folder has (the other kinds, .XVS, .VSH and .ESH, are not in it).
static func load_shape2d(dir: String, name: String) -> Dictionary:
	var out := {}
	var pvs_path := dir.path_join(name.to_upper() + ".PVS")
	var pvs := ResFile.load_file(pvs_path) if FileAccess.file_exists(pvs_path) else null
	if pvs != null:
		for id in pvs.chunks:
			if not id.begins_with("!"):
				out[id] = StuntsSprite.parse(pvs.chunks[id])
		return out
	var pes := ResFile.load_file(dir.path_join(name.to_upper() + ".PES"))
	if pes == null:
		return out
	var palmap := PackedByteArray(range(16))
	if pes.chunks.has("!MGA"):
		palmap = (pes.chunks["!MGA"] as PackedByteArray).slice(16, 32)
	for id in pes.chunks:
		if not id.begins_with("!"):
			out[id] = StuntsSprite.parse_ega(pes.chunks[id], palmap)
	return out


## The race in memory: the config's track as the track menu reads it.
func _load_track(config: Dictionary) -> Track:
	if config.get("track_data") is Track:
		return config["track_data"]
	var path := Menus.track_file(screen.data_dir, config)
	var track: Track = Track.load_file(path) if path != "" else null
	if track == null:
		track = Track.new()
		track.items.resize(Track.SIZE * Track.SIZE)
		track.terrain.resize(Track.SIZE * Track.SIZE)
	return track


func free_nodes() -> void:
	if viewport != null:
		viewport.queue_free()
		viewport = null


static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v
