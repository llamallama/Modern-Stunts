class_name DrawingShading
extends RefCounted
## A plugin's shading stage (ViewRegistry.set_shading) and track surface
## (ViewRegistry.set_track_surface) spliced into the race's drawing shaders at
## four comment markers, which stay comments without one.

## After render_mode: the stage's code and the position varyings.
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

## The parts of the track that views.set_track_surface tells apart.
const PART_DEFINES := """#define PART_OTHER 0
#define PART_TERRAIN 1
#define PART_FENCE 2
#define PART_ELEMENT 3
#define PART_SIGN 4
"""

## A depth camera sees LAYER_DEPTH but not layer 1, which every camera that
## draws the picture sees.
const _DEPTH_TEST := "(CAMERA_VISIBLE_LAYERS & %du) == %du"


## `seat` is the view's (TrackView.seat), as the stage's STAGE_SEAT. A
## surface only goes into faces, after the stage's colour and not for a depth
## camera.
static func compose(template: String, stage: Dictionary, seat: int, kind := Kind.FACES, surface := {}) -> String:
	var staged := not stage.is_empty()
	var surfaced := not surface.is_empty() and kind == Kind.FACES
	if not staged and not surfaced:
		return template
	var depth := ViewRegistry.layer_bit(ViewRegistry.LAYER_DEPTH)
	var depth_test := _DEPTH_TEST % [depth | ViewRegistry.layer_bit(1), depth]
	var lines := PackedStringArray()
	for line in template.split("\n"):
		var at := line.find(VERTEX)
		if at >= 0:
			var indent := line.substr(0, at)
			lines.append("%sshade_world = %s;" % [indent, line.substr(at + VERTEX.length())])
			lines.append("%sshade_eye = shade_world - INV_VIEW_MATRIX[3].xyz;" % indent)
			if surfaced:
				lines.append("%sshade_material = int(round(COLOR.a * 255.0));" % indent)
				lines.append("%sshade_part = int(CUSTOM1.w) >> 1;" % indent)
			if staged:
				lines.append("%sif (%s)" % [indent, depth_test])
				if kind == Kind.DECALS or kind == Kind.LINES:
					lines.append("%s\tPOSITION = vec4(2.0, 2.0, 2.0, 1.0);" % indent)
				else:
					lines.append("%s\tPOSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(shade_world, 1.0));" % indent)
		elif line.strip_edges() == DECLARE:
			lines.append(declare(stage, seat, surface if surfaced else {}))
			lines.append("varying vec3 shade_world;")
			lines.append("varying vec3 shade_eye;")
			if surfaced:
				lines.append("varying flat int shade_material;")
				lines.append("varying flat int shade_part;")
		elif line.strip_edges() == DEPTH:
			if staged:
				lines.append("\tif (%s) {" % depth_test)
				lines.append("\t\tALBEDO = stage_depth(shade_world);")
				lines.append("\t} else {")
			# derivatives are read before any discard can stop a neighbour
			lines.append(_facing(kind))
		elif line.strip_edges() == END:
			if staged:
				lines.append("\tALBEDO = stage_shade(ALBEDO, shade_world, facing);")
			if surfaced:
				lines.append("\tALBEDO = surface_shade(ALBEDO, shade_material, shade_part, shade_world, facing, shade_eye);")
			if staged:
				lines.append("\t}")
		else:
			lines.append(line)
	return "\n".join(lines)


## The code for the view of `seat`: the stage's, then the surface's.
static func declare(stage: Dictionary, seat: int, surface := {}) -> String:
	var code := "#define STAGE_SEAT %d\n%s" % [seat, str(stage.get("code", ""))]
	if not surface.is_empty():
		code += "\n%s%s" % [PART_DEFINES, str(surface["code"])]
	return code


## The face's normal on the camera's side, from the derivatives of its offset
## from the camera: world positions are too large to keep them precise.
static func _facing(kind: Kind) -> String:
	if kind == Kind.SPHERES or kind == Kind.LINES:
		return "\tvec3 facing = vec3(0.0);"
	return "\tvec3 facing = normalize(cross(dFdx(shade_eye), dFdy(shade_eye)));\n" \
		+ "\tif (dot(facing, shade_eye) > 0.0) facing = -facing;"


## A renderer's drawing materials with their vanilla shader code; each one
## gets the stage's shader from set_shading (TrackMesh, ShapeMesh).
class Materials:
	extends RefCounted
	## Material -> [its vanilla shader code, Kind].
	var _templates := {}
	var _stage := {}
	var _surface := {}
	var _seat := 0

	## `material` draws `code`, through the shading stage when there is one.
	func keep(material: ShaderMaterial, code: String, kind := Kind.FACES) -> void:
		_templates[material] = [code, kind]
		material.shader = DrawingShading.shader(DrawingShading.compose(code, _stage, _seat, kind, _surface))

	## `copy` (of `base`) draws as `base` does; nothing for a material not kept.
	func keep_like(copy: ShaderMaterial, base: Material) -> void:
		if _templates.has(base):
			keep(copy, _templates[base][0], _templates[base][1])

	## `base`'s vanilla shader code, "" for a material not kept.
	func code_of(base: Material) -> String:
		return _templates[base][0] if _templates.has(base) else ""

	## Every material through `stage` (ViewRegistry.shading) for the view of
	## `seat`; {} for none.
	func set_shading(stage: Dictionary, seat: int) -> void:
		_stage = stage
		_recompile(seat)

	## Every face material through `surface` (ViewRegistry.track_surface)
	## for the view of `seat`; {} for none.
	func set_surface(surface: Dictionary, seat: int) -> void:
		_surface = surface
		_recompile(seat)

	func _recompile(seat: int) -> void:
		_seat = seat
		for material: ShaderMaterial in _templates:
			keep(material, _templates[material][0], _templates[material][1])


static var _shaders := {}


## One Shader per code, shared, so a new race does not compile them again.
static func shader(code: String) -> Shader:
	if not _shaders.has(code):
		var made := Shader.new()
		made.code = code
		_shaders[code] = made
	return _shaders[code]
