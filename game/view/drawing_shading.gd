class_name DrawingShading
extends RefCounted
## A plugin's shading stage (ViewRegistry.set_shading) spliced into the race's
## drawing shaders at four comment markers, which stay comments without one.

## After render_mode: the stage's code and the world position varying.
const DECLARE := "//SHADE_DECLARE"
## Ends vertex(), followed on its line by the vertex's world position.
const VERTEX := "//SHADE_VERTEX "
## Starts a depth camera's branch in fragment(), before any dither discard,
## so a dithered face writes its whole depth.
const DEPTH := "//SHADE_DEPTH"
## Ends fragment(): the stage's colour.
const END := "//SHADE_END"

## What a template draws: faces; decals, which lie on a face that casts for
## them; spheres, camera-facing discs without a facing; lines, with neither.
enum Kind { FACES, DECALS, SPHERES, LINES }

const _DEPTH_TEST := "(CAMERA_VISIBLE_LAYERS & %du) != 0u"


## `seat` is the view's (TrackView.seat), as the stage's STAGE_SEAT.
static func compose(template: String, stage: Dictionary, seat: int, kind := Kind.FACES) -> String:
	if stage.is_empty():
		return template
	var depth_test := _DEPTH_TEST % ViewRegistry.layer_bit(ViewRegistry.LAYER_DEPTH)
	var lines := PackedStringArray()
	for line in template.split("\n"):
		var at := line.find(VERTEX)
		if at >= 0:
			var indent := line.substr(0, at)
			lines.append("%sshade_world = %s;" % [indent, line.substr(at + VERTEX.length())])
			lines.append("%sif (%s)" % [indent, depth_test])
			if kind == Kind.DECALS or kind == Kind.LINES:
				lines.append("%s\tPOSITION = vec4(2.0, 2.0, 2.0, 1.0);" % indent)
			else:
				lines.append("%s\tPOSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(shade_world, 1.0));" % indent)
		elif line.strip_edges() == DECLARE:
			lines.append(declare(stage, seat))
			lines.append("varying vec3 shade_world;")
		elif line.strip_edges() == DEPTH:
			lines.append("\tif (%s) {" % depth_test)
			lines.append("\t\tALBEDO = stage_depth(shade_world);")
			lines.append("\t} else {")
			# derivatives are read before any discard can stop a neighbour
			lines.append(_facing(kind))
		elif line.strip_edges() == END:
			lines.append("\tALBEDO = stage_shade(ALBEDO, shade_world, facing);")
			lines.append("\t}")
		else:
			lines.append(line)
	return "\n".join(lines)


## The stage's code for the view of `seat`.
static func declare(stage: Dictionary, seat: int) -> String:
	return "#define STAGE_SEAT %d\n%s" % [seat, str(stage["code"])]


## The face's normal on the camera's side, from the position's derivatives.
static func _facing(kind: Kind) -> String:
	if kind == Kind.SPHERES or kind == Kind.LINES:
		return "\tvec3 facing = vec3(0.0);"
	return "\tvec3 facing = normalize(cross(dFdx(shade_world), dFdy(shade_world)));\n" \
		+ "\tif (dot(facing, CAMERA_POSITION_WORLD - shade_world) < 0.0) facing = -facing;"
