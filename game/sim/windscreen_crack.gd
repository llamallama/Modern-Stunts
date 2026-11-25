class_name WindscreenCrack
extends RefCounted
## Windscreen cracks after a crash seen from inside (init_crak, seg003), from
## GAME.PRE's `crak` lines and `cinf` lines shown per stage (docs/formats.md).

const WIDTH := 320
const HEIGHT := 200

## Lines read from `crak`: the real file has 77.
const MAX_LINES := 1024

var lines: Array[Vector4i] = []
var stages: Array[int] = []


static func parse(crak: PackedByteArray, cinf: PackedByteArray) -> WindscreenCrack:
	var c := WindscreenCrack.new()
	for i in mini(crak.size() / 8, MAX_LINES):
		c.lines.append(Vector4i(crak.decode_s16(i * 8), crak.decode_s16(i * 8 + 2), crak.decode_s16(i * 8 + 4), crak.decode_s16(i * 8 + 6)))
	if cinf.size() < 2:
		return c
	for i in mini(cinf.decode_s16(0), (cinf.size() - 2) / 2):
		c.stages.append(clampi(cinf.decode_s16(2 + i * 2), 0, c.lines.size()))
	return c


## A stage lasts fps / 7 frames.
func line_count(frames: int, fps: int) -> int:
	if stages.is_empty():
		return 0
	var stage := frames / maxi(fps / 7, 1)
	if stage >= stages.size():
		stage = stages.size() - 1
	return stages[stage]


## Each line in `line_color` between shadow lines a row above and below;
## `top` and `height` are the 3D view's rows (0 and 200 without dashboard).
func render(count: int, top: int, height: int, line_color: Color, shadow_color: Color) -> Image:
	var img := Image.create(WIDTH, HEIGHT, false, Image.FORMAT_RGBA8)
	for i in count:
		var l := lines[i]
		var y1 := l.y * height / HEIGHT
		var y2 := l.w * height / HEIGHT
		PreRenderLine.draw(img, l.x, y1 + top - 1, l.z, y2 + top - 1, shadow_color)
		PreRenderLine.draw(img, l.x, y1 + top + 1, l.z, y2 + top + 1, shadow_color)
		PreRenderLine.draw(img, l.x, y1 + top, l.z, y2 + top, line_color)
	return img
