extends StuntsPlugin
## A car from the data layer: car "HARL", the Countach (COUN) of the game folder copied under a new
## id at start (game_file, game_res, add_file, add_chunk), its name, short name and car-menu text new
## (CARHARL.RES's gnam, gsna, edes) and its paint recoloured: in each of its shape's paint jobs the
## body's polygons alternate between that paint's colour and another paint's, a harlequin check. The
## same handling and the same dashboards. No flags or env vars.
## The shape's layout (docs/formats.md): a header (vertices, primitives, paints, 0), the vertices
## (three s16 each), two culling tables (4 bytes per primitive), then each primitive: type, flags,
## one material byte per paint job, its vertex indices (type 1 one, 2 a line, 3-10 a polygon of that
## many, 11 a sphere of two, 12 a wheel of six).

const FROM := "COUN"
const TO := "HARL"
## Paint job p's checks take paint (p + SHIFT)'s colour on every other body polygon.
const SHIFT := 3
const TEXT := "Harlequin Edition]Lamborghini Countach]]Mid Engine, RW Drive]Painted by a jester]in two of its own colours.]Honks not included.]Price on request]"


func _plugin_loaded() -> void:
	var car := game_res("CAR%s.RES" % FROM)
	var shape := game_res("ST%s.P3S" % FROM)
	if car == null or shape == null:
		fail("no CAR%s.RES or ST%s.P3S in the game folder" % [FROM, FROM])
		return
	add_file("CAR%s.RES" % TO, game_file("CAR%s.RES" % FROM))
	add_chunk("CAR%s.RES" % TO, "gnam", "Harlequin Countach".to_ascii_buffer())
	add_chunk("CAR%s.RES" % TO, "gsna", "Harl".to_ascii_buffer())
	add_chunk("CAR%s.RES" % TO, "edes", TEXT.to_ascii_buffer())
	var changed := 0
	for id: String in shape.chunks:
		var bytes: PackedByteArray = shape.chunks[id]
		if id.begins_with("car"):
			var out := _harlequin(bytes)
			changed += out[1]
			bytes = out[0]
		add_chunk("ST%s.P3S" % TO, id, bytes)
	for prefix in ["STDA", "STDB"]:
		var dash := game_file("%s%s.PVS" % [prefix, FROM])
		if not dash.is_empty():
			add_file("%s%s.PVS" % [prefix, TO], dash)
	log_info("car %s: %d body polygons repainted" % [TO, changed])


## The shape chunk with every other body polygon (one whose colour differs between paint jobs) in a
## shifted paint's colour; [bytes, how many changed].
static func _harlequin(src: PackedByteArray) -> Array:
	var b := src.duplicate()
	var verts := b[0]
	var prims := b[1]
	var paints := b[2]
	if paints < 2:
		return [b, 0]
	var at := 4 + verts * 6 + prims * 8
	var body := 0
	for i in prims:
		if at + 2 + paints > b.size():
			break
		var type := b[at]
		var mats := b.slice(at + 2, at + 2 + paints)
		var varies := false
		for p in paints:
			varies = varies or mats[p] != mats[0]
		if varies and type >= 3 and type <= 10:
			if body % 2 == 1:
				for p in paints:
					b[at + 2 + p] = mats[(p + SHIFT) % paints]
			body += 1
		at += 2 + paints + _vertex_count(type)
	return [b, (body + 1) / 2]


static func _vertex_count(type: int) -> int:
	match type:
		11:
			return 2
		12:
			return 6
	return clampi(type, 1, 10)
