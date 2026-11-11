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
## Each primitive: {type, flags, materials: PackedByteArray, indices: PackedByteArray, cull1, cull2: view sector masks}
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
	var s := StuntsShape.new()
	var num_verts := data[0]
	var num_prims := data[1]
	s.num_paints = data[2]
	var pos := 4
	for i in num_verts:
		s.verts.append(Vector3(data.decode_s16(pos), data.decode_s16(pos + 2), data.decode_s16(pos + 4)))
		pos += 6
	var cull1_start := pos
	pos += num_prims * 8  # two culling tables, 4 bytes per primitive each
	for i in num_prims:
		var type := data[pos]
		var flags := data[pos + 1]
		pos += 2
		var materials := data.slice(pos, pos + s.num_paints)
		pos += s.num_paints
		var count := vertex_count(type)
		var indices := data.slice(pos, pos + count)
		pos += count
		s.prims.append({"type": type, "flags": flags, "materials": materials, "indices": indices, "cull1": data.decode_u32(cull1_start + i * 4), "cull2": data.decode_u32(cull1_start + num_prims * 4 + i * 4)})
	return s
