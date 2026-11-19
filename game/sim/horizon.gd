class_name Horizon
extends RefCounted
## The horizon: the sky/ground split, the skyline strips and the 8 cloud shapes
## of frame.c / skybox_op (asmorig/seg003.asm) and skybox_op_helper2.
##
## The original fills the 3D view with the sky colour (material 17) above and
## the ground colour (material 16) below the horizon, draws the four skyline
## strips of the track's scenery file (scen, sce2, sce3, sce4 of DESERT.PVS and
## the others: a 1024 pixel wide panorama, 1 pixel per 1/1024 turn of heading)
## with their bottom edge on the horizon row, and, at the highest detail level,
## 8 flat cloud shapes (cld1-cld3) 15000 units away.
##
## Everything here is in the original's 320x200 picture: columns 0-319, rows
## 0-199, +x east/right, +y up, +z forward in the camera frame, angles in
## 1/1024 turns. `plan` is skybox_op: it returns what the shader draws.

## The five scenery files in the order of the track's skybox byte (the file names at aDesert).
const NAMES := ["DESERT", "TROPICAL", "ALPINE", "CITY", "COUNTRY"]
## The strips in panorama order; the sprite_putimage_and_alt calls of skybox_op_helper2 put them at columns 0, 320, 512, 832.
const STRIPS := ["scen", "sce2", "sce3", "sce4"]
const PANORAMA_WIDTH := 1024
const HORIZON_DISTANCE := 0x3A98
const HORIZON_SPAN := 0x4650
## word_3BE34: the clouds' angles around the horizon (1/1024 turns).
const CLOUD_ANGLES := [30, 200, 320, 400, 530, 700, 880, 960]
## off_3BE44: game3dshapes + 0x420, 0x40A, 0x3F4 (22 bytes each) are the shapes 48, 47 and 46.
const CLOUD_SHAPES := ["cld3", "cld2", "cld1", "cld3", "cld2", "cld1", "cld3", "cld2"]
const CLOUD_HEIGHT := 0xAE6
const CLOUD_DISTANCE := 15000

## The panorama, RGBA with the strips' bottoms on the last row; transparent above each strip.
var panorama: Image
## The panorama sharper, `sharp_scale` times its size, when a strip has a picture (StuntsSprite.hires:
## ViewRegistry.set_picture; the others' pixels repeated); null without (not in the original).
var sharp: Image
var sharp_scale := 1
## skybox_current / word_454CE: the shortest and the tallest strip.
var min_height := 0
var max_height := 0


## load_skybox: reads the scenery file of the skybox byte (the 8 bit of the argument only
## re-reads the colours) and joins the strips. Null if the file is missing.
static func load_dir(dir: String, skybox: int, palette: PackedColorArray) -> Horizon:
	var index := skybox & 7
	if index >= NAMES.size():
		return null  # the original would read past the name table
	var res := ResFile.load_file(dir.path_join(NAMES[index] + ".PVS"))
	if res == null:
		return null
	var strips: Array[StuntsSprite] = []
	for id in STRIPS:
		if not res.chunks.has(id):
			return null
		strips.append(StuntsSprite.parse(res.chunks[id]))
	var sky := Horizon.new()
	sky.min_height = strips[0].height
	for s in strips:
		sky.min_height = mini(sky.min_height, s.height)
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
	return sky


# ---- the original's matrices, with float maths (the original's are 14 bit fixed point) ----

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


## mat_rot_zxy(roll, pitch, 0, 1) (frame.c's var_mat): the camera's matrix without the heading.
## mat_multiply multiplies left * right, so this is Z * X: pitch first, then roll.
static func level_matrix_apply(v: Vector3, pitch: int, roll: int) -> Vector3:
	return _rz(_rx(v, pitch), roll)


## skybox_parameter: +1 when the camera's forward axis (0, 0, 1000) stays in front after var_mat, else -1.
static func parameter(pitch: int, roll: int) -> int:
	return 1 if level_matrix_apply(Vector3(0, 0, 1000), pitch, roll).z > 0.0 else -1


## projectiondata9 / 10 and the centre column / row of set_projection(0x23, rows / 6, 0x140, rows) with
## `rows` the picture's height (dashbmp_y: 200 without a dashboard). Integers as the original.
static func projection(rows: int) -> Dictionary:
	var a1 := (((0x23 << 11) / 0x168) >> 1)
	var a2 := ((((rows / 6) << 11) / 0x168) >> 1)
	var p3 := 0x140 >> 1
	var p6 := rows >> 1
	var fx := BtoVm.cos_fast(a1) * p3 / BtoVm.sin_fast(a1)
	var fy := BtoVm.cos_fast(a2) * p6 / BtoVm.sin_fast(a2)
	return {"fx": fx, "fy": fy, "cx": p3, "cy": p6}


## vector_to_point for a vector in front of the camera (z > 0): the original's screen column and row.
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


## skybox_op. `cam_y` is the camera's height in world units, `heading`/`pitch`/`roll` the
## angles of the camera (car_rot_x_2, car_rot_y_2, car_rot_z_3), `top`/`bottom` the 3D
## view's rows (rect_windshield), `rows` the picture height the projection was set with.
## Returns {mode, skyheight, ...}:
##   "sky" / "ground": the whole view;
##   "flat": sky above row `skyheight`, strips on it, ground below;
##   "steps": the same in `slices` slices of (320 / slices) columns whose rows are
##            `y0 + dy * i / slices` (slice i), the original's way to draw a rolled horizon;
##   "ground_above": param -1 and roll 0, ground above `skyheight` and sky below;
##   "line": the sky and the ground are the two sides of the line p1-p2 (no strips).
static func plan(cam_y: int, pitch: int, roll: int, top: int, bottom: int, rows: int) -> Dictionary:
	var param := parameter(pitch, roll)
	var proj := projection(rows)
	var result := {"param": param, "mode": "sky", "skyheight": 0}
	if roll != 0:
		var v1 := level_matrix_apply(Vector3(HORIZON_SPAN * param, -cam_y, HORIZON_DISTANCE * param), pitch, roll)
		var v2 := level_matrix_apply(Vector3(-HORIZON_SPAN * param, -cam_y, HORIZON_DISTANCE * param), pitch, roll)
		if v1.z < 0.0 or v2.z < 0.0:
			return result
		var p1 := to_point(v1, proj)
		var p2 := to_point(v2, proj)
		result.p1 = p1
		result.p2 = p2
		if p1.x > 320 and p2.x > 320:
			result.mode = "sky" if p1.y < p2.y else "ground"
			return result
		if p1.x < 0 and p2.x < 0:
			result.mode = "ground" if p1.y <= p2.y else "sky"
			return result
		if bottom < p1.y and bottom < p2.y:
			result.mode = "ground" if p1.x <= p2.x else "sky"
			return result
		if top > p1.y and top > p2.y:
			result.mode = "ground" if p1.x >= p2.x else "sky"
			return result
		if p2.x < 0 and p1.x > 320:
			var clipped := _clip(p2, p1, top, bottom)
			if not clipped.is_empty() and absi(clipped.y_top - clipped.y_bottom) < 0x60:
				var left := -1
				if clipped.x_top == 0:
					left = clipped.y_top
					result.dy = clipped.y_bottom - clipped.y_top
				elif clipped.x_top == 319:
					left = clipped.y_bottom
					result.dy = clipped.y_top - clipped.y_bottom
				if left >= 0:
					result.mode = "steps"
					result.y0 = left
					result.slices = mini(absi(result.dy) + 1, 32)
					return result
		result.mode = "line"
		return result
	var v := level_matrix_apply(Vector3(0, -cam_y, HORIZON_DISTANCE * param), pitch, roll)
	if v.z < 0.0:
		return result
	result.skyheight = maxi(to_point(v, proj).y, top)
	result.mode = "flat" if param == 1 else "ground_above"
	return result


## The horizon as Chocolate Stunts draws it at any tilt (c/hires/skybox_hires.c, skybox_hires_render;
## not in the original, which leaves the strips out in plan's "line" case): the horizon plane
## y + param * cam_y / HORIZON_DISTANCE * z = 0, its normal turned by the camera (level_matrix_apply),
## gives each picture point (x, y), relative to `center`, a height above the horizon
## `horizon - ny * y + above_x * x` (above 0 is sky; the strips' rows counted up from it) and a panorama
## column `phase + along_y * y + ny * x` (mod 1024). `length` 0: the camera looks straight up or down.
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


## draw_line_related: the segment a-b clipped to columns 0-319 and rows top to bottom - 1, its end points
## ordered by row. {x_top, y_top, x_bottom, y_bottom}, empty if nothing is left.
## DEVIATION: the original clips with its interpolation tables (word_2F448, off_2F44A) and its own rounding;
## this clips in floating point and rounds to the nearest row, which can differ by a row.
static func _clip(a: Vector2, b: Vector2, top: int, bottom: int) -> Dictionary:
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	var limits := [[-d.x, a.x - 0.0], [d.x, 319.0 - a.x], [-d.y, a.y - top], [d.y, (bottom - 1) - a.y]]
	for l in limits:
		var p: float = l[0]
		var q: float = l[1]
		if p == 0.0:
			if q < 0.0:
				return {}
		else:
			var r := q / p
			if p < 0.0:
				if r > t1:
					return {}
				t0 = maxf(t0, r)
			else:
				if r < t0:
					return {}
				t1 = minf(t1, r)
	var c := a + d * t0
	var e := a + d * t1
	var start := Vector2i(roundi(c.x), roundi(c.y))
	var end := Vector2i(roundi(e.x), roundi(e.y))
	if start.y > end.y:
		var swap := start
		start = end
		end = swap
	return {"x_top": start.x, "y_top": start.y, "x_bottom": end.x, "y_bottom": end.y}


## The cloud placements of frame.c's "Draw 8 shapes": for each, {shape, pos} with pos the camera-frame
## position (original axes, units) of the shape's origin, or no entry when it is not drawn.
## The shape itself is turned by the same matrix (var_mat2 = var_mat: the heading cancels).
## `random` is run_game_random.
static func clouds(cam_y: int, heading: int, pitch: int, roll: int, random: int) -> Array:
	var out := []
	for i in 8:
		var si: int = (CLOUD_ANGLES[i] + heading + random) & 0x3FF
		if si < 0x87 or si > 0x379:
			# mat_rot_y(si) applied to (0, h, 15000): x = 15000 * sin(si); z is then set to 15000
			var heading_frame := Vector3(CLOUD_DISTANCE * sin(_unit(si)), CLOUD_HEIGHT - cam_y, CLOUD_DISTANCE)
			var pos := level_matrix_apply(heading_frame, pitch, roll)
			if pos.z > 0xC8:
				out.append({"shape": CLOUD_SHAPES[i], "pos": pos})
	return out
