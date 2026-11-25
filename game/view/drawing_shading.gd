class_name DrawingShading
extends RefCounted
## A plugin's shading stage (ViewRegistry.set_shading) spliced into the race's
## drawing shaders at four comment markers, which stay comments without one.

## After render_mode: the stage's code and the world position varying.
const DECLARE := "//SHADE_DECLARE"
## Ends vertex(), followed on its line by the vertex's world position.
const VERTEX := "//SHADE_VERTEX "
## Starts fragment(): a depth camera's branch.
const DEPTH := "//SHADE_DEPTH"
## Ends fragment(): the stage's colour.
const END := "//SHADE_END"

const _LAYER_TEST := "(CAMERA_VISIBLE_LAYERS & %du) != 0u"


## `surface` false for lines and spheres: they cast nothing and have no facing.
static func compose(template: String, stage: Dictionary, surface := true) -> String:
	if stage.is_empty():
		return template
	var depth_test := _LAYER_TEST % ViewRegistry.layer_bit(ViewRegistry.LAYER_DEPTH)
	var seat_test := _LAYER_TEST % ViewRegistry.layer_bit(ViewRegistry.LAYER_SEAT)
	var lines := PackedStringArray()
	for line in template.split("\n"):
		var at := line.find(VERTEX)
		if at >= 0:
			var indent := line.substr(0, at)
			lines.append("%sshade_world = %s;" % [indent, line.substr(at + VERTEX.length())])
			lines.append("%sif (%s)" % [indent, depth_test])
			if surface:
				lines.append("%s\tPOSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));" % indent)
			else:
				lines.append("%s\tPOSITION = vec4(2.0, 2.0, 2.0, 1.0);" % indent)
		elif line.strip_edges() == DECLARE:
			lines.append(str(stage["code"]))
			lines.append("varying vec3 shade_world;")
		elif line.strip_edges() == DEPTH:
			lines.append("\tif (%s) {" % depth_test)
			lines.append("\t\tALBEDO = stage_depth(shade_world);")
			lines.append("\t} else {")
		elif line.strip_edges() == END:
			lines.append(_facing(surface))
			lines.append("\tALBEDO = stage_shade(ALBEDO, shade_world, facing, %s ? 1 : 0);" % seat_test)
			lines.append("\t}")
		else:
			lines.append(line)
	return "\n".join(lines)


## The face's normal on the camera's side, from the position's derivatives.
static func _facing(surface: bool) -> String:
	if not surface:
		return "\tvec3 facing = vec3(0.0);"
	return "\tvec3 facing = normalize(cross(dFdx(shade_world), dFdy(shade_world)));\n" \
		+ "\tif (dot(facing, CAMERA_POSITION_WORLD - shade_world) < 0.0) facing = -facing;"
