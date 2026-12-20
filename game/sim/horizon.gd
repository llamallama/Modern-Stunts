class_name Horizon
extends RefCounted
## Sky, ground, skyline strips and clouds of skybox_op (seg003); tilted as
## Chocolate Stunts draws it (a deviation). In the 320x200 picture, +y up.

## By the track's skybox byte (aDesert).
const NAMES := ["DESERT", "TROPICAL", "ALPINE", "CITY", "COUNTRY"]
## A 1024 pixel panorama, one pixel per 1/1024 turn (skybox_op_helper2).
const STRIPS := ["scen", "sce2", "sce3", "sce4"]
const PANORAMA_WIDTH := 1024
const HORIZON_DISTANCE := 0x3A98
## word_3BE34: the clouds' angles around the horizon (1/1024 turns).
const CLOUD_ANGLES := [30, 200, 320, 400, 530, 700, 880, 960]
## off_3BE44: game3dshapes 48, 47, 46.
const CLOUD_SHAPES := ["cld3", "cld2", "cld1", "cld3", "cld2", "cld1", "cld3", "cld2"]
const CLOUD_HEIGHT := 0xAE6
const CLOUD_DISTANCE := 15000

## The strips' bottoms on the last row; transparent above each strip.
var panorama: Image
## `sharp_scale` times the size when a strip has a sharper picture
## (set_picture), else null; transparent where it has the sky's colour.
var sharp: Image
var sharp_scale := 1
## word_454CE: the tallest strip.
var max_height := 0


## The skybox's strips scen..sce4; empty if the file or a strip is missing or
## unreadable, or the index is past the name table (the original reads past).
static func load_strips(dir: String, skybox: int) -> Array[StuntsSprite]:
	var out: Array[StuntsSprite] = []
	var index := skybox & 7
	if index >= NAMES.size():
		return out
	var res := ResFile.load_file(dir.path_join(NAMES[index] + ".PVS"))
	if res == null:
		return out
	for id in STRIPS:
		if not res.chunks.has(id):
			out.clear()
			return out
		var strip := StuntsSprite.parse(res.chunks[id])
		if strip == null:
			out.clear()
			return out
		out.append(strip)
	return out


## load_skybox (whose bit 8 only re-reads the colours); null if the file is
## missing.
static func load_dir(dir: String, skybox: int, palette: PackedColorArray) -> Horizon:
	var strips := load_strips(dir, skybox)
	if strips.is_empty():
		return null
	var sky := Horizon.new()
	for s in strips:
		sky.max_height = maxi(sky.max_height, s.height)
	sky.panorama = Image.create(PANORAMA_WIDTH, sky.max_height, false, Image.FORMAT_RGBA8)
	sky.panorama.fill(Color(0, 0, 0, 0))
	var x := 0
	for s in strips:
		for j in s.height:
			for i in s.width:
				sky.panorama.set_pixel(x + i, sky.max_height - s.height + j, palette[s.pixels[i + j * s.width]])
		x += s.width
	for s in strips:
		sky.sharp_scale = maxi(sky.sharp_scale, s.hires_scale())
	if sky.sharp_scale > 1:
		var k := sky.sharp_scale
		sky.sharp = sky.panorama.duplicate() as Image
		sky.sharp.resize(PANORAMA_WIDTH * k, sky.max_height * k, Image.INTERPOLATE_NEAREST)
		x = 0
		for s in strips:
			if s.hires != null:
				sky.sharp.blit_rect(s.hires_at(k), Rect2i(0, 0, s.width * k, s.height * k), Vector2i(x, sky.max_height - s.height) * k)
			x += s.width
		sky.sharp = _without_color(sky.sharp, palette[MaterialColors.PALETTE_INDEX[MaterialColors.SKY]])
	return sky


## `image` (RGBA8) with every pixel of exactly `color` transparent.
static func _without_color(image: Image, color: Color) -> Image:
	var opaque := PackedByteArray([color.r8, color.g8, color.b8, 255]).decode_s32(0)
	var pixels := image.get_data().to_int32_array()
	for i in pixels.size():
		if pixels[i] == opaque:
			pixels[i] = 0
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, pixels.to_byte_array())


# The original's matrices in floats, not its 14 bit fixed point.

static func _unit(angle: int) -> float:
	return angle * TAU / 1024.0


## mat_rot_x: y' = c y - s z, z' = s y + c z.
static func _rx(v: Vector3, angle: int) -> Vector3:
	var c := cos(_unit(angle))
	var s := sin(_unit(angle))
	return Vector3(v.x, c * v.y - s * v.z, s * v.y + c * v.z)


## mat_rot_z: x' = c x - s y, y' = s x + c y.
static func _rz(v: Vector3, angle: int) -> Vector3:
	var c := cos(_unit(angle))
	var s := sin(_unit(angle))
	return Vector3(c * v.x - s * v.y, s * v.x + c * v.y, v.z)


## mat_rot_zxy(roll, pitch, 0, 1), var_mat: the camera without heading,
## Z * X (pitch first).
static func level_matrix_apply(v: Vector3, pitch: int, roll: int) -> Vector3:
	return _rz(_rx(v, pitch), roll)


## skybox_parameter: +1 when (0, 0, 1000) stays in front after var_mat.
static func parameter(pitch: int, roll: int) -> int:
	return 1 if level_matrix_apply(Vector3(0, 0, 1000), pitch, roll).z > 0.0 else -1


## projectiondata9/10 and centre of set_projection(0x23, rows / 6, 0x140,
## rows), in integers; `rows` is dashbmp_y (200 without a dashboard).
static func projection(rows: int) -> Dictionary:
	var a1 := (((0x23 << 11) / 0x168) >> 1)
	var a2 := ((((rows / 6) << 11) / 0x168) >> 1)
	var p3 := 0x140 >> 1
	var p6 := rows >> 1
	var fx := BtoVm.cos_fast(a1) * p3 / BtoVm.sin_fast(a1)
	var fy := BtoVm.cos_fast(a2) * p6 / BtoVm.sin_fast(a2)
	return {"fx": fx, "fy": fy, "cx": p3, "cy": p6}


## vector_to_point, for z > 0.
static func to_point(v: Vector3, proj: Dictionary) -> Vector2:
	if v.z <= 0.0:
		return Vector2(0x8000, 0x8000)
	var x := int(floorf(v.x))
	var y := int(floorf(v.y))
	var z := int(floorf(v.z))
	var px: int = (absi(x) * int(proj.fx)) / z
	var py: int = (absi(y) * int(proj.fy)) / z
	px = int(proj.cx) + (px if x >= 0 else -px)
	py = int(proj.cy) + (-py if y >= 0 else py)
	return Vector2(clampi(px, -0x7D00, 0x7D00), clampi(py, -0x7D00, 0x7D00))


## Chocolate's skybox_hires_render: height above horizon `horizon - ny*y +
## above_x*x`, column `phase + along_y*y + ny*x`; length 0 looks straight up.
static func tilted(cam_y: int, heading: int, pitch: int, roll: int, rows: int) -> Dictionary:
	var param := parameter(pitch, roll)
	var proj := projection(rows)
	var fx := float(proj.fx)
	var fy := float(proj.fy)
	var n := level_matrix_apply(Vector3(0.0, 1.0, float(param) * cam_y / HORIZON_DISTANCE), pitch, roll)
	var length := sqrt(n.x * n.x + n.y * n.y)
	if length > 0.0:
		n /= length
	var phase := float(int(proj.cx) - ((heading + 512) & 0x3FF)) + (512.0 if param < 0 else 0.0)
	return {"center": Vector2(proj.cx, proj.cy), "ny": n.y, "along_y": n.x * fx / fy, "above_x": n.x * fy / fx,
		"horizon": n.z * fy, "length": length, "phase": phase}


## Visible clouds as {shape, pos in the camera frame}, turned by var_mat (the
## heading cancels); `random` is run_game_random.
static func clouds(cam_y: int, heading: int, pitch: int, roll: int, random: int) -> Array:
	var out := []
	for i in 8:
		var si: int = (CLOUD_ANGLES[i] + heading + random) & 0x3FF
		if si < 0x87 or si > 0x379:
			# mat_rot_y(si) of (0, h, 15000), then z set back to 15000
			var heading_frame := Vector3(CLOUD_DISTANCE * sin(_unit(si)), CLOUD_HEIGHT - cam_y, CLOUD_DISTANCE)
			var pos := level_matrix_apply(heading_frame, pitch, roll)
			if pos.z > 0xC8:
				out.append({"shape": CLOUD_SHAPES[i], "pos": pos})
	return out
