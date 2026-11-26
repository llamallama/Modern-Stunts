class_name StuntsShape
extends RefCounted
## One 3D shape from a shape resource (format in docs/formats.md).

const PRIM_PARTICLE := 1
const PRIM_LINE := 2
const PRIM_SPHERE := 11
const PRIM_WHEEL := 12

const PRIM_FLAG_TWOSIDED := 1
const PRIM_FLAG_ZBIAS := 2

## Chocolate's shape3d_mesh.c: the H3D ground of car0 and of the race shapes.
const H3D_SHOWROOM_GROUND := 0.0
const H3D_RACE_GROUND := -6.0

## Types 3 to 10 are polygons of that many corners.
static func is_polygon(type: int) -> bool:
	return type > PRIM_LINE and type < PRIM_SPHERE


var verts := PackedVector3Array()
var num_paints := 0
## For an H3D car: its 3SH shape, whose wheel vertices the physics and
## steering drive, and the H3D scaling (see `parse_h3d`).
var classic: StuntsShape = null
var h3d_scale := 1.0
var h3d_ground := H3D_RACE_GROUND
## {type, flags, materials, indices, cull1, cull2 (view sector masks)}
var prims: Array[Dictionary] = []


static func vertex_count(type: int) -> int:
	if type < PRIM_PARTICLE or type > PRIM_WHEEL:
		return 0
	if type == PRIM_SPHERE:
		return 2
	if type == PRIM_WHEEL:
		return 6
	return type


static func parse(data: PackedByteArray) -> StuntsShape:
	if data.size() < 4:
		return null
	var s := StuntsShape.new()
	var num_verts := data[0]
	var num_prims := data[1]
	s.num_paints = data[2]
	var pos := 4
	if pos + num_verts * 6 + num_prims * 8 > data.size():
		return null
	for i in num_verts:
		s.verts.append(Vector3(data.decode_s16(pos), data.decode_s16(pos + 2), data.decode_s16(pos + 4)))
		pos += 6
	var cull1_start := pos
	pos += num_prims * 8  # two culling tables
	for i in num_prims:
		if pos + 2 + s.num_paints > data.size():
			return null
		var type := data[pos]
		var flags := data[pos + 1]
		pos += 2
		var materials := data.slice(pos, pos + s.num_paints)
		pos += s.num_paints
		var count := vertex_count(type)
		if pos + count > data.size():
			return null
		var indices := PackedInt32Array()
		for k in count:
			if data[pos + k] >= num_verts:
				return null
			indices.append(data[pos + k])
		pos += count
		s.prims.append({"type": type, "flags": flags, "materials": materials, "indices": indices, "cull1": data.decode_u32(cull1_start + i * 4), "cull2": data.decode_u32(cull1_start + num_prims * 4 + i * 4)})
	return s


## Chocolate Stunts' H3D car mesh (format in docs/formats.md); `ground` is
## H3D_RACE_GROUND for the racing shapes, H3D_SHOWROOM_GROUND for car0.
static func parse_h3d(data: PackedByteArray, classic: StuntsShape, scale: float, ground: float) -> StuntsShape:
	if data.size() < 8 or classic == null or classic.verts.size() < CarWheelShape.FIRST_VERT + CarWheelShape.TOTAL_VERTS:
		return null
	var nv := data.decode_u16(0)
	var np := data.decode_u16(2)
	var npaints := data.decode_u16(4)
	var fraction_bits := data.decode_u16(6)
	if nv < 32 or np == 0 or npaints == 0 or npaints != classic.num_paints or fraction_bits > 8:
		return null
	if 8 + nv * 6 + np * 8 > data.size():
		return null
	var s := StuntsShape.new()
	s.num_paints = npaints
	s.classic = classic
	s.h3d_scale = scale
	s.h3d_ground = ground
	var divisor := float(1 << fraction_bits)
	var pos := 8
	for i in nv:
		var v := Vector3(data.decode_s16(pos), data.decode_s16(pos + 2), data.decode_s16(pos + 4))
		pos += 6
		if i >= 32:
			v /= divisor
		elif i >= 8:
			v = classic.verts[i]
		s.verts.append(s.scaled(v))
	var cull1_start := pos
	pos += np * 8
	var index_size := 2 if nv > 255 else 1
	for i in np:
		if pos + 2 + npaints > data.size():
			return null
		var type := data[pos]
		var flags := data[pos + 1]
		pos += 2
		var materials := data.slice(pos, pos + npaints)
		pos += npaints
		var count := vertex_count(type)
		if pos + count * index_size > data.size():
			return null
		var indices := PackedInt32Array()
		for k in count:
			var index := data.decode_u16(pos + k * 2) if index_size == 2 else data[pos + k]
			if index >= nv:
				return null
			indices.append(index)
		pos += count * index_size
		s.prims.append({"type": type, "flags": flags, "materials": materials, "indices": indices, "cull1": data.decode_u32(cull1_start + i * 4), "cull2": data.decode_u32(cull1_start + np * 4 + i * 4)})
	return s if pos == data.size() else null


## x and z scaled about 0, y about the ground plane.
func scaled(v: Vector3) -> Vector3:
	if h3d_scale == 1.0:
		return v
	return Vector3(v.x * h3d_scale, h3d_ground + (v.y - h3d_ground) * h3d_scale, v.z * h3d_scale)


## Wheel vertices 8-31 follow the classic shape, moved by steering and springs.
func sync_wheels_from_classic() -> void:
	if classic == null:
		return
	for i in range(CarWheelShape.FIRST_VERT, CarWheelShape.FIRST_VERT + CarWheelShape.TOTAL_VERTS):
		verts[i] = scaled(classic.verts[i])
