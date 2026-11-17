class_name OpponentData
extends RefCounted
## A computer driver from the game folder's OPP<n>.RES or OPP<n>.PRE (file_load_resfile tries .RES
## first), n = gameconfig.game_opponenttype. The race uses `nam` (the driver's initials, text
## resource "enam"), `sped` (16 speeds: [0] lowers the engine's pull in update_car_speed, the rest
## are the target speeds sub_18D60 picks per path piece) and the route load_opponent_data
## (BtoVm.load_opponent) works out from them. A driver with single chunks from a plugin (GameFiles)
## is held as the plain archive of its chunks. The rest of the file (`edes`, `ed*`/`ev*`
## texts, `winn`/`lose`) belongs to the menus and the evaluation screen.
##
## The opponent's car is not part of the file: the original's menu gives it the player's car with
## the other paint (game_playermaterial xor 1) unless another is picked.

var number := 0
var initials := ""
var sped := PackedByteArray()
var path := PackedByteArray()
var nam := PackedByteArray()
var res: ResFile
## The file as load_opponent_data holds it in memory (PackLayout, with the 256 bytes after it that
## sped[element] can reach), and where its sped and path chunks sit in it.
var memory := PackedByteArray()
var sped_at := -1
var path_at := -1


## The drivers in the game folder: OPP1, OPP2, ... up to the first number with no file.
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
		# a driver given chunk by chunk: its archive as a plain .RES, zeros after it
		o.memory = r.to_bytes()
		o.memory.resize((PackLayout.paragraphs(o.memory.size()) + PackLayout.paragraphs(256)) * PackLayout.PARAGRAPH)
	else:
		o.memory = PackLayout.load_with_tail(file, 256)
	if o.memory.size() >= 6:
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


## OPP<n>.RES, else OPP<n>.PRE; in the game (GameFiles) the one of the highest level, so a
## plugin's OPP1.RES stands for the original's OPP1.PRE and one below it does not.
static func _file(dir: String, n: int) -> String:
	return GameFiles.first_of(PackedStringArray([dir.path_join("OPP%d.RES" % n), dir.path_join("OPP%d.PRE" % n)]))
