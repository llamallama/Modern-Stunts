class_name OpponentData
extends RefCounted
## A computer driver (OPP<n>.RES else .PRE): `nam` (initials), `sped` ([0] cuts
## the engine's pull, the rest are sub_18D60's per-piece targets) and `path`.

var number := 0
var initials := ""
var sped := PackedByteArray()
var path := PackedByteArray()
var nam := PackedByteArray()
var res: ResFile
## The file as load_opponent_data holds it (PackLayout, plus the 256 bytes that
## sped[element] can reach past it), and where its sped and path chunks sit.
var memory := PackedByteArray()
var sped_at := -1
var path_at := -1


## OPP1, OPP2, ... up to the first number with no file.
static func numbers(dir: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n := 1
	while _file(dir, n) != "":
		out.append(n)
		n += 1
	return out


static func load_driver(dir: String, n: int) -> OpponentData:
	var file := _file(dir, n)
	if file == "":
		return null
	var r := ResFile.load_file(file)
	if r == null or not r.chunks.has("sped"):
		return null
	var o := OpponentData.new()
	o.number = n
	o.res = r
	o.sped = r.chunks["sped"]
	o.path = r.chunks.get("path", PackedByteArray())
	o.nam = r.chunks.get("enam", PackedByteArray([0]))
	o.initials = o.nam.get_string_from_ascii()
	if GameFiles.has_chunks(file):
		# a plugin's driver given chunk by chunk: a plain .RES, zeros after it
		o.memory = r.to_bytes()
		o.memory.resize((PackLayout.paragraphs(o.memory.size()) + PackLayout.paragraphs(256)) * PackLayout.PARAGRAPH)
	else:
		o.memory = PackLayout.load_with_tail(file, 256)
	if o.memory.size() >= 6 and 6 + o.memory.decode_u16(4) * 8 <= o.memory.size():
		var count := o.memory.decode_u16(4)
		var data := 6 + count * 8
		for i in count:
			var id := o.memory.slice(6 + i * 4, 10 + i * 4).get_string_from_ascii()
			var at := data + o.memory.decode_u32(6 + count * 4 + i * 4)
			if id == "sped":
				o.sped_at = at
			elif id == "path":
				o.path_at = at
	return o


## OPP<n>.RES else .PRE, of the highest level (GameFiles): a plugin's OPP1.RES
## replaces the original's OPP1.PRE, one from a lower level does not.
static func _file(dir: String, n: int) -> String:
	return GameFiles.first_of(PackedStringArray([dir.path_join("OPP%d.RES" % n), dir.path_join("OPP%d.PRE" % n)]))
