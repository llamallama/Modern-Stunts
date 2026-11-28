extends "api_group.gd"
## The entry object's `game_files`: the game's files from the player's Stunts
## folder, with the plugin's versions above them. Switch-off removes those.

## The chunks of a car's RES file that copy_car's texts set.
const _CAR_TEXTS := {"name": "gnam", "short_name": "gsna", "text": "edes"}
## A car id's letters and digits, which end its files' names.
const _CAR_ID_LENGTH := 4

static var _car_id := RegEx.create_from_string("^[A-Z0-9]{%d}$" % _CAR_ID_LENGTH)


func _init(record: PluginRecord) -> void:
	super(record, "game_files")


## Game file `name` (such as "CARNEWC.RES") above the original's. False for a
## bad name.
func add_file(name: String, bytes: PackedByteArray) -> bool:
	if _off("add_file") or _bad_name("add_file", name):
		return false
	GameFiles.add_bytes(_record.info, name, bytes)
	return true


## Chunk `chunk` (four characters, such as "edes") of resource file `name`,
## above the original's. False for a bad name or chunk.
func add_chunk(name: String, chunk: String, bytes: PackedByteArray) -> bool:
	if _off("add_chunk") or _bad_name("add_chunk", name):
		return false
	if not _is_chunk_id(chunk):
		return _refuse("add_chunk", "a chunk is four ASCII characters, not \"%s\"" % chunk)
	GameFiles.add_chunk(_record.info, name, chunk, bytes)
	return true


## Game file `name` as the layers give it. Empty for a bad name, and when no
## layer has it (no warning).
func read_bytes(name: String) -> PackedByteArray:
	if _off("read_bytes") or _bad_name("read_bytes", name):
		return PackedByteArray()
	return GameFiles.bytes(_path(name))


## Resource file `name` with its chunks. Null for a bad name or a file that
## does not parse, and when no layer has it (no warning).
func load_res(name: String) -> ResFile:
	if _off("load_res") or _bad_name("load_res", name) or not GameFiles.exists(_path(name)):
		return null
	var bytes := GameFiles.bytes(_path(name))
	var res := ResFile.from_bytes(bytes) if not bytes.is_empty() else null
	if res == null:
		_refuse("load_res", "%s is not a resource file" % name)
	return res


## Every car: {id, name, short_name, source ("game", "cars", or "plugin"),
## plugin (the adding plugin's id, else "")}.
func cars() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _off("cars"):
		return out
	var dir := _game_dir()
	for car_id in StuntsData.car_ids(dir):
		var car_dir := StuntsData.car_dir(dir, car_id)
		var file := car_dir.path_join("CAR%s.RES" % car_id)
		var from := GameFiles.giver(file) if car_dir == dir else {"source": "cars", "plugin": ""}
		var res := ResFile.load_file(file) if GameFiles.exists(file) else null
		out.append({"id": car_id, "name": _text(res, _CAR_TEXTS["name"]),
			"short_name": _text(res, _CAR_TEXTS["short_name"]),
			"source": from.get("source", "game"), "plugin": from.get("plugin", "")})
	return out


## New car `car_id` from `from_car_id`'s files. `texts` sets its name,
## short_name, and text. False for a bad or taken id, or a missing source.
func copy_car(car_id: String, from_car_id: String, texts := {}) -> bool:
	if _off("copy_car"):
		return false
	car_id = car_id.to_upper()
	from_car_id = from_car_id.to_upper()
	if not _is_car_id(car_id) or not _is_car_id(from_car_id):
		return _refuse("copy_car", "car ids are four letters or digits (%s, %s)" % [car_id, from_car_id])
	var dir := _game_dir()
	if GameFiles.exists(_path("CAR%s.RES" % car_id)):
		return _refuse("copy_car", "car %s is there already" % car_id)
	var car := GameFiles.bytes(_path("CAR%s.RES" % from_car_id))
	var shape := StuntsData.car_file(dir, "ST" + from_car_id, ".P3S", ".3SH")
	if car.is_empty() or not GameFiles.exists(shape):
		return _refuse("copy_car", "no CAR%s.RES or ST%s shape in the game files" % [from_car_id, from_car_id])
	var info := _record.info
	GameFiles.add_bytes(info, "CAR%s.RES" % car_id, car)
	for key: String in _CAR_TEXTS:
		if texts.has(key):
			GameFiles.add_chunk(info, "CAR%s.RES" % car_id, _CAR_TEXTS[key], str(texts[key]).to_ascii_buffer())
	var files := [shape, dir.path_join("ST%s.H3D" % from_car_id)]
	for prefix in ["STDA", "STDB"]:
		files.append(StuntsData.car_file(dir, prefix + from_car_id, ".PVS", ".VSH"))
	for file: String in files:
		if GameFiles.exists(file):
			var stem := file.get_file().get_basename()
			var copy := stem.left(stem.length() - _CAR_ID_LENGTH) + car_id + "." + file.get_extension()
			GameFiles.add_bytes(info, copy, GameFiles.bytes(file))
	return true


## Recolors `map` (old -> new) on car `car_id`'s `part` in paint job `paint`
## (-1 all). The number of primitives changed. -1 for an unknown car or part.
func recolor_car(car_id: String, map: Dictionary, part := "paint", paint := -1) -> int:
	if _off("recolor_car"):
		return -1
	if not part in CarPaint.PARTS:
		_refuse("recolor_car", "no part %s; the parts are %s" % [part, CarPaint.PARTS])
		return -1
	car_id = car_id.to_upper()
	var file := StuntsData.car_file(_game_dir(), "ST" + car_id, ".P3S", ".3SH")
	var res := ResFile.load_file(file) if _is_car_id(car_id) and GameFiles.exists(file) else null
	if res == null:
		_refuse("recolor_car", "car %s has no shape" % car_id)
		return -1
	var recolor := CarPaint.recolor_fn(map, part, paint)
	var changed := 0
	for chunk: String in res.chunks:
		if not chunk.begins_with("car"):
			continue
		var out := CarPaint.repaint(res.chunks[chunk], recolor)
		if int(out["changed"]) > 0:
			GameFiles.add_chunk(_record.info, file.get_file(), chunk, out["bytes"])
			changed += int(out["changed"])
	return changed


## New material colors. The first new material number, -1 for an empty array
## or when the numbers are used up.
func add_colors(colors: Array[Color]) -> int:
	if _off("add_colors"):
		return -1
	if colors.is_empty():
		_refuse("add_colors", "no colors given")
		return -1
	var first := CarPaint.add_colors(colors, _id())
	if first < 0:
		_refuse("add_colors", "no room for %d more colors" % colors.size())
	return first


## A game file's name is one name in the game folder, so it has no slash.
func _bad_name(call_name: String, name: String) -> bool:
	var why := name_problem(name)
	if why == "" and name.contains("/"):
		why = "%s names a folder; game files have none" % name
	if why == "":
		return false
	_refuse(call_name, why)
	return true


func _game_dir() -> String:
	return _record.host.game.data_dir()


func _path(name: String) -> String:
	return _game_dir().path_join(name)


static func _is_car_id(car_id: String) -> bool:
	return _car_id.search(car_id) != null


static func _is_chunk_id(chunk: String) -> bool:
	if chunk.length() != 4:
		return false
	for i in 4:
		if chunk.unicode_at(i) < 0x20 or chunk.unicode_at(i) > 0x7E:
			return false
	return true


## A resource text chunk without its 0, "" when there is none.
static func _text(res: ResFile, chunk: String) -> String:
	if res == null or not res.chunks.has(chunk):
		return ""
	return (res.chunks[chunk] as PackedByteArray).get_string_from_ascii().strip_edges()
