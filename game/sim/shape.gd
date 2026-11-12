class_name StuntsShape
extends RefCounted
## One 3D shape from a Stunts shape resource (see restunts src/resfile/shape.cpp).

const PRIM_PARTICLE := 1
const PRIM_LINE := 2
const PRIM_SPHERE := 11
const PRIM_WHEEL := 12

const PRIM_FLAG_TWOSIDED := 1
const PRIM_FLAG_ZBIAS := 2

var verts := PackedVector3Array()
var num_paints := 0
## For a car shape from an H3D file (Chocolate Stunts' high resolution model): the car's own 3SH shape,
## whose wheel vertices the physics and steering drive, and how the H3D shape is scaled (see `parse_h3d`).
var classic: StuntsShape = null
var h3d_scale := 1.0
var h3d_ground := -6.0
## Each primitive: {type, flags, materials: PackedByteArray, indices: PackedInt32Array, cull1, cull2: view sector masks}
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
	pos += num_prims * 8  # two culling tables, 4 bytes per primitive each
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
			indices.append(data[pos + k])
		pos += count
		s.prims.append({"type": type, "flags": flags, "materials": materials, "indices": indices, "cull1": data.decode_u32(cull1_start + i * 4), "cull2": data.decode_u32(cull1_start + num_prims * 4 + i * 4)})
	return s


## Chocolate Stunts' H3D car mesh (shape3d_mesh.c `hires_shape3d_mesh_decode`, `hires_shape3d_decode_car_meshes`): the
## shape header is verts, prims, paints and the fraction bits as u16; vertices are s16 triples, the first 32
## (the native body controls and the four wheels) whole numbers, the rest divided by 2^fraction bits; then the
## two cull tables, then the primitives, whose indices are u16 when there are more than 255 vertices. The
## wheel vertices 8-31 are those of the classic 3SH shape; every vertex is scaled by `scale` about the ground
## plane (x and z about 0, y about `ground`: -6 for the racing shapes, 0 for car0).
static func parse_h3d(data: PackedByteArray, classic: StuntsShape, scale: float, ground: float) -> StuntsShape:
	if data.size() < 8 or classic == null or classic.verts.size() < 32:
		return null
	var nv := data.decode_u16(0)
	var np := data.decode_u16(2)
	var npaints := data.decode_u16(4)
	var fraction_bits := data.decode_u16(6)
	if nv < 32 or np == 0 or npaints == 0 or npaints != classic.num_paints or fraction_bits > 8:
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
		var type := data[pos]
		var flags := data[pos + 1]
		pos += 2
		var materials := data.slice(pos, pos + npaints)
		pos += npaints
		var count := vertex_count(type)
		var indices := PackedInt32Array()
		for k in count:
			indices.append(data.decode_u16(pos + k * 2) if index_size == 2 else data[pos + k])
		pos += count * index_size
		s.prims.append({"type": type, "flags": flags, "materials": materials, "indices": indices, "cull1": data.decode_u32(cull1_start + i * 4), "cull2": data.decode_u32(cull1_start + np * 4 + i * 4)})
	return s if pos == data.size() else null


## A vertex scaled as the H3D car mesh asks: x and z about 0, y about the ground plane.
func scaled(v: Vector3) -> Vector3:
	if h3d_scale == 1.0:
		return v
	return Vector3(v.x * h3d_scale, h3d_ground + (v.y - h3d_ground) * h3d_scale, v.z * h3d_scale)


## Copies the classic shape's wheel vertices (8-31), which steering and suspension move, scaled.
func sync_wheels_from_classic() -> void:
	if classic == null:
		return
	for i in range(8, 32):
		verts[i] = scaled(classic.verts[i])
