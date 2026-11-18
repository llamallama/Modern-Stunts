class_name StuntsData
extends RefCounted
## Loads the original game's files from a user-supplied directory. In the game (GameFiles.setup)
## every file of it comes through GameFiles: the cars/ folders and the plugins' layers are levels
## of it, so car_dir is the game folder and car_ids lists every level's cars; without that (the
## direct race, the tools) the game folder, then the cars/ folders, as they are.

var shapes := {}  # four-character name -> StuntsShape
var palette := PackedColorArray()
## SDGAME2.PVS: ex01-ex03 (explosion), left, righ (arrows), by chunk id.
var sprites := {}


static func load_dir(dir: String) -> StuntsData:
	var data := StuntsData.new()
	for file in ["GAME1.P3S", "GAME2.P3S"]:
		var res := ResFile.load_file(dir.path_join(file))
		if res == null:
			return null
		for id in res.chunks:
			if not data.shapes.has(id):
				data.shapes[id] = StuntsShape.parse(res.chunks[id])
	var pvs := ResFile.load_file(dir.path_join("SDMAIN.PVS"))
	if pvs != null and pvs.chunks.has("!pal"):
		data.palette = _parse_palette(pvs.chunks["!pal"])
	var game2 := ResFile.load_file(dir.path_join("SDGAME2.PVS"))
	if game2 != null:
		for id in ["ex01", "ex02", "ex03", "left", "righ"]:
			if game2.chunks.has(id):
				data.sprites[id] = StuntsSprite.parse(game2.chunks[id])
	return data


## 16 header bytes, then a VGA palette: 256 entries of 6-bit RGB.
static func _parse_palette(bytes: PackedByteArray) -> PackedColorArray:
	const HEADER := 16
	var pal := PackedColorArray()
	for i in 256:
		var o := HEADER + i * 3
		if o + 2 >= bytes.size():
			pal.append(Color.MAGENTA)
			continue
		pal.append(Color(bytes[o] / 63.0, bytes[o + 1] / 63.0, bytes[o + 2] / 63.0))
	return pal


## Folders with extra cars: `cars/` beside the executable, and `cars/` in the project
## root (two levels above build/<platform>/, or res://.. in the editor).
static func custom_car_dirs() -> PackedStringArray:
	var base := OS.get_executable_path().get_base_dir()
	var dirs := PackedStringArray([base.path_join("cars"), base.path_join("../../cars").simplify_path()])
	if OS.has_feature("editor"):
		dirs.append(ProjectSettings.globalize_path("res://../cars"))
	return dirs


## The folder that holds car `id`: the game folder if it has CAR<id>.RES (the
## original cars win), else the first custom car folder that does. In the game: the game folder,
## whose lookup (GameFiles) finds the car in its levels.
static func car_dir(game_dir: String, id: String) -> String:
	if GameFiles.covers(game_dir.path_join("CAR.RES")):
		return game_dir
	var file := "CAR%s.RES" % id.to_upper()
	if FileAccess.file_exists(game_dir.path_join(file)):
		return game_dir
	for dir in custom_car_dirs():
		if FileAccess.file_exists(dir.path_join(file)):
			return dir
	return game_dir


## Every car id in the game folder and the custom car folders (in the game, every level of
## GameFiles: the cars of the plugins on too).
static func car_ids(game_dir: String) -> PackedStringArray:
	var ids := PackedStringArray()
	var covered := GameFiles.covers(game_dir.path_join("CAR.RES"))
	for dir in PackedStringArray([game_dir]) + (PackedStringArray() if covered else custom_car_dirs()):
		if not covered and not DirAccess.dir_exists_absolute(dir):
			continue
		for f in GameFiles.names(dir):
			if f.begins_with("CAR") and f.ends_with(".RES") and f.length() == 11 and not f.substr(3, 4) in ids:
				ids.append(f.substr(3, 4))
	ids.sort()
	return ids


## A car file by its original extension (.P3S, .PVS) or the unpacked one custom
## cars come with (.3SH, .VSH; same chunks, ResFile reads both).
static func car_file(dir: String, stem: String, packed_ext: String, plain_ext: String) -> String:
	var path := dir.path_join(stem + packed_ext)
	return path if GameFiles.exists(path) else dir.path_join(stem + plain_ext)


## The world-scale car body shape ("car1"): the ST*.H3D model when the car ships one (Chocolate Stunts'
## high resolution mesh), else the ST*.P3S one.
static func load_car_shape(dir: String, id: String) -> StuntsShape:
	var classic := load_car_chunk(dir, id, "car1")
	var h3d := load_h3d_shape(dir, id, "car1", classic)
	return h3d if h3d != null else classic


## Any shape chunk of the car's ST*.P3S file: car0-car2 and exp0-exp3 (the
## pieces that fly off in a crash).
static func load_car_chunk(dir: String, id: String, chunk: String) -> StuntsShape:
	var res := ResFile.load_file(car_file(dir, "ST%s" % id.to_upper(), ".P3S", ".3SH"))
	if res == null or not res.chunks.has(chunk):
		return null
	return StuntsShape.parse(res.chunks[chunk])


## One shape (car0-car2) of the car's ST<id>.H3D file, or null when there is none or it does not decode
## (shape3d_mesh.c: the classic shape stays in use). Container: "H3D\0", version u16 (2 or 3), count u16, in
## version 3 a scale numerator and denominator u16, then count entries of name[4], offset u32, length u32.
static func load_h3d_shape(dir: String, id: String, name: String, classic: StuntsShape) -> StuntsShape:
	var path := dir.path_join("ST%s.H3D" % id.to_upper())
	if classic == null or not GameFiles.exists(path):
		return null
	var data := GameFiles.read(path)
	if data.size() < 12 or data.slice(0, 3).get_string_from_ascii() != "H3D":
		return null
	var version := data.decode_u16(4)
	var count := data.decode_u16(6)
	var header := 8
	var scale := 1.0
	if version == 3:
		header = 12
		var den := data.decode_u16(10)
		if den == 0 or data.decode_u16(8) == 0:
			return null
		scale = float(data.decode_u16(8)) / den
	elif version != 2:
		return null
	for i in count:
		var rec := header + i * 12
		if rec + 12 > data.size():
			return null
		if data.slice(rec, rec + 4).get_string_from_ascii() == name:
			var offset := data.decode_u32(rec + 4)
			var length := data.decode_u32(rec + 8)
			if offset + length > data.size():
				return null
			return StuntsShape.parse_h3d(data.slice(offset, offset + length), classic, scale, 0.0 if name == "car0" else -6.0)
	return null
