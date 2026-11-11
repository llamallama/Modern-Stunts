class_name StuntsData
extends RefCounted
## Loads the original game's files from a user-supplied directory.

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
## original cars win), else the first custom car folder that does.
static func car_dir(game_dir: String, id: String) -> String:
	var file := "CAR%s.RES" % id.to_upper()
	if FileAccess.file_exists(game_dir.path_join(file)):
		return game_dir
	for dir in custom_car_dirs():
		if FileAccess.file_exists(dir.path_join(file)):
			return dir
	return game_dir


## Every car id in the game folder and the custom car folders.
static func car_ids(game_dir: String) -> PackedStringArray:
	var ids := PackedStringArray()
	for dir in PackedStringArray([game_dir]) + custom_car_dirs():
		for f in DirAccess.get_files_at(dir):
			if f.begins_with("CAR") and f.ends_with(".RES") and f.length() == 11 and not f.substr(3, 4) in ids:
				ids.append(f.substr(3, 4))
	ids.sort()
	return ids


## A car file by its original extension (.P3S, .PVS) or the unpacked one custom
## cars come with (.3SH, .VSH; same chunks, ResFile reads both).
static func car_file(dir: String, stem: String, packed_ext: String, plain_ext: String) -> String:
	var path := dir.path_join(stem + packed_ext)
	return path if FileAccess.file_exists(path) else dir.path_join(stem + plain_ext)


## The world-scale car body shape ("car1") from the car's ST*.P3S file.
static func load_car_shape(dir: String, id: String) -> StuntsShape:
	return load_car_chunk(dir, id, "car1")


## Any shape chunk of the car's ST*.P3S file: car0-car2 and exp0-exp3 (the
## pieces that fly off in a crash).
static func load_car_chunk(dir: String, id: String, chunk: String) -> StuntsShape:
	var res := ResFile.load_file(car_file(dir, "ST%s" % id.to_upper(), ".P3S", ".3SH"))
	if res == null or not res.chunks.has(chunk):
		return null
	return StuntsShape.parse(res.chunks[chunk])
