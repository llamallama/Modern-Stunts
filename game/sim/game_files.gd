class_name GameFiles
extends RefCounted
## The layered lookup of the original's files (not in the original): every read of a file of the
## game folder (ResFile.load_file, GameFont.load_file, StuntsData's cars, OpponentData, PackLayout,
## Sound's songs, so Horizon, the menus' pictures and texts and file_load_audiores' .KMS files)
## asks here instead of opening the path. No flags or env vars.
##
## Levels, top first: the plugins' "above" layers, the last loaded first; the game folder itself
## (`root`, set by Game, exact file names); the `cars/` folders (StuntsData.custom_car_dirs, exact
## names, only their cars' files: the custom car scan is this case of it); the plugins' "below"
## layers, in load order. A layer is a plugin's folder (StuntsPlugin.add_data, plugin.cfg's `data` /
## `data_below`) or files a plugin gives from code (add_bytes, add_chunk, always above). In a plugin's folder a file stands
## for the game folder's file of that name in any case (CARNEWC.RES, sdmsel.pvs); a folder named
## after a file (MAIN.RES/, SDMSEL.PVS/) holds single chunks of it, each file named by its chunk id
## (case kept) with any extension after it ("wai.txt" is chunk "wai"), in the bytes the unpacked
## file holds (a 2D shape's 16-byte header and pixels, a text without its 0). A resource file
## (ResFile) is the whole file of the highest level that has one, its chunks replaced by those of
## the levels above it (the higher wins) and given those of the levels below it that it lacks; a
## file no level has whole is made of chunks alone (read gives such a file empty, bytes the plain
## archive). Other files (fonts, songs) are whole files only; the sound drivers and voices are
## never looked up. Paths outside the game folder (tracks, replays, high scores) are never looked
## up, and nothing is ever written to the game folder. Without a root (the direct race, the headless
## tools) and with no plugin layer and no custom car every lookup is the plain read of today.
## A plugin layer, above or below, that changes what the race reads from the files of a car, a
## driver or the track pieces that are there without it (a CAR<id>.RES "simd", GAME.PRE "wall" /
## "plan", a driver's sped, path and the memory after sped, OPP<n>.RES and OPP<n>.PRE as one)
## makes its plugin a sim plugin (PluginInfo.sim_reason, counted by PluginHost.any_sim_plugin_on)
## whatever its manifest says; a new car or driver does not.

## The game folder, simplified; "" until setup.
static var root := ""
## The plugins' layers above the game folder, in load order (the last is the highest).
static var _above: Array[Layer] = []
## The layers below it, in the order consulted: the cars/ folders, then the plugins' in load order.
static var _below: Array[Layer] = []
## Each plugin's layer of files given from code, by plugin id.
static var _memory := {}
## Goes up with every change of the levels (Game reads the palette, font and pointer again).
static var version := 0


## One level: a plugin's folder (or files from code), or a cars/ folder.
class Layer:
	## The plugin whose layer it is; null for a cars/ folder.
	var owner: PluginInfo
	var dir := ""
	## Names matched in any case (a plugin's layer), else exactly (a cars/ folder).
	var nocase := true
	## Name key -> a path or the bytes (PackedByteArray).
	var files := {}
	## Name key -> chunk id -> a path or the bytes.
	var chunks := {}
	## Name key -> the name the listing shows (upper case in a plugin's layer).
	var names := {}

	func key(file: String) -> String:
		return file.to_upper() if nocase else file


## The game folder `dir` and its cars/ folders; every plugin layer gone. A cars/ folder gives only
## the files of its cars (CAR<id>.RES, ST<id>.*, STDA<id>.*, STDB<id>.*) that neither the game
## folder nor an earlier cars/ folder has a CAR<id>.RES for, as StuntsData.car_dir picks them.
static func setup(dir: String) -> void:
	root = _norm(dir)
	_above.clear()
	_below.clear()
	_memory.clear()
	version += 1
	var taken := {}
	if DirAccess.dir_exists_absolute(root):
		for f in DirAccess.get_files_at(root):
			if _car_id(f) != "":
				taken[_car_id(f).to_upper()] = true
	for cars in StuntsData.custom_car_dirs():
		if not DirAccess.dir_exists_absolute(cars) or _below.any(func(l: Layer) -> bool: return l.dir == cars):
			continue
		var all := DirAccess.get_files_at(cars)
		var ids := {}
		for f in all:
			var id := _car_id(f).to_upper()
			if id != "" and not taken.has(id):
				ids[id] = true
		var layer := Layer.new()
		layer.dir = cars
		layer.nocase = false
		for f in all:
			var stem := f.get_basename().to_upper()
			for prefix in ["CAR", "STDA", "STDB", "ST"]:
				if stem.begins_with(prefix) and ids.has(stem.substr(prefix.length())):
					layer.files[f] = cars.path_join(f)
					layer.names[f] = f
					break
		taken.merge(ids)
		if not layer.files.is_empty():
			_below.append(layer)


## The car id of a CAR<id>.RES file name, "" for any other name.
static func _car_id(file: String) -> String:
	return file.substr(3, 4) if file.length() == 11 and file.begins_with("CAR") and file.ends_with(".RES") else ""


## `path` is a file of the game folder, looked up through the levels.
static func covers(path: String) -> bool:
	return root != "" and (not _above.is_empty() or not _below.is_empty()) and _norm(path.get_base_dir()) == root


## Any plugin gave files.
static func has_plugin_layers() -> bool:
	return not _above.is_empty() or _below.any(func(l: Layer) -> bool: return l.owner != null)


## The file's bytes from the highest level that has it whole; empty for a file made of chunks
## alone (bytes builds it); the plain read when none has it (or the path is not the game folder's).
static func read(path: String) -> PackedByteArray:
	if covers(path):
		for level in _levels():
			var src: Variant = _whole(level, path)
			if src != null:
				return _bytes(src)
		if has_chunks(path):
			return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


## Some level has single chunks of the file.
static func has_chunks(path: String) -> bool:
	if not covers(path):
		return false
	for level in _levels():
		if not _chunks(level, path).is_empty():
			return true
	return false


## The file as the levels give it: a resource file with single chunks in some level as the plain
## (unpacked) archive load_res makes of it, any other the read; empty when no level has it.
static func bytes(path: String) -> PackedByteArray:
	if has_chunks(path):
		var res := load_res(path)
		return res.to_bytes() if res != null else PackedByteArray()
	return read(path) if exists(path) else PackedByteArray()


## The first of `paths` (one file under other names, such as OPP1.RES and OPP1.PRE) that the
## highest level has whole, the earlier first within a level; else the first some level has as
## chunks; "" when none. Not the game folder's: the first that exists.
static func first_of(paths: PackedStringArray) -> String:
	if paths.is_empty():
		return ""
	if not covers(paths[0]):
		for p in paths:
			if FileAccess.file_exists(p):
				return p
		return ""
	var levels := _levels()
	for level in levels:
		for p in paths:
			if _whole(level, p) != null:
				return p
	for level in levels:
		for p in paths:
			if not _chunks(level, p).is_empty():
				return p
	return ""


## Some level has the file, whole or as chunks.
static func exists(path: String) -> bool:
	if not covers(path):
		return FileAccess.file_exists(path)
	for level in _levels():
		if _whole(level, path) != null or not _chunks(level, path).is_empty():
			return true
	return false


## read without the plugins' layers when the game folder or a cars/ folder has the file (what
## the original's memory held: LegacyLayout), else bytes.
static func read_vanilla_first(path: String) -> PackedByteArray:
	if covers(path):
		for level in _levels():
			if level is Layer and (level as Layer).owner != null:
				continue
			var src: Variant = _whole(level, path)
			if src != null:
				return _bytes(src)
	return bytes(path)


## The game folder or a cars/ folder has the file whole (exists without the plugins' layers).
static func vanilla_has(path: String) -> bool:
	if not covers(path):
		return FileAccess.file_exists(path)
	for level in [null] + _below:
		if (level == null or (level as Layer).owner == null) and _whole(level, path) != null:
			return true
	return false


## The names of the game folder's files with those of every level (a plugin's in upper case), for
## `dir` the game folder; else the folder's own listing.
static func names(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	if DirAccess.dir_exists_absolute(dir):
		out = DirAccess.get_files_at(dir)
	if root == "" or _norm(dir) != root:
		return out
	var seen := {}
	for f in out:
		seen[f] = true
	for layer: Layer in _below + _above:
		for k in layer.names:
			var n: String = layer.names[k]
			if not seen.has(n):
				seen[n] = true
				out.append(n)
	return out


## Who gives game file `path` now: the highest level that has it whole, else (made of chunks alone)
## the highest with a chunk of it, as {source: "game" (the game folder), "cars" (a cars/ folder) or
## "plugin", plugin: the plugin's id ("" for the others)}; {} when no level has it.
static func giver(path: String) -> Dictionary:
	if not covers(path):
		return {"source": "game", "plugin": ""} if FileAccess.file_exists(path) else {}
	for level in _levels():
		if _whole(level, path) != null:
			return _giver_of(level)
	for level in _levels():
		if not _chunks(level, path).is_empty():
			return _giver_of(level)
	return {}


static func _giver_of(level: Variant) -> Dictionary:
	if level == null:
		return {"source": "game", "plugin": ""}
	var owner := (level as Layer).owner
	return {"source": "plugin", "plugin": owner.id} if owner != null else {"source": "cars", "plugin": ""}


## ResFile.load_file of a game folder file: see the header.
static func load_res(path: String) -> ResFile:
	var levels := _levels()
	var base := -1
	var res: ResFile = null
	for i in levels.size():
		var src: Variant = _whole(levels[i], path)
		if src != null:
			base = i
			var raw := _bytes(src)
			if not raw.is_empty():
				res = ResFile.from_bytes(raw)
			break
	var overlay := false
	for level in levels:
		if not _chunks(level, path).is_empty():
			overlay = true
			break
	if not overlay:
		if res == null and (base < 0 or _bytes(_whole(levels[base], path)).is_empty()):
			if base < 0:
				FileAccess.get_file_as_bytes(path)  # the error a plain read gives
			push_error("Cannot read %s" % path)
		return res
	if res == null:
		res = ResFile.new()
	var top := base if base >= 0 else levels.size()
	# the base's own and those above it, the lower first so the higher wins
	for i in range(mini(top, levels.size() - 1), -1, -1):
		var c := _chunks(levels[i], path)
		for id in c:
			res.chunks[id] = _bytes(c[id])
	# below it, only what is not there yet, the higher first
	for i in range(top + 1, levels.size()):
		var c := _chunks(levels[i], path)
		for id in c:
			if not res.chunks.has(id):
				res.chunks[id] = _bytes(c[id])
	return res


## Plugin `owner`'s folder `dir` as a layer above (or below) the game folder: its files and its
## chunk folders (a folder named after a file). Returns the number of files and chunks it gives.
static func add_folder(owner: PluginInfo, dir: String, above: bool) -> int:
	if not DirAccess.dir_exists_absolute(dir):
		push_warning("[%s] no data folder %s." % [owner.id, dir])
		return 0
	var layer := Layer.new()
	layer.owner = owner
	layer.dir = dir
	var count := 0
	var files := Array(DirAccess.get_files_at(dir))
	files.sort()
	for f: String in files:
		layer.files[layer.key(f)] = dir.path_join(f)
		layer.names[layer.key(f)] = f.to_upper()
		count += 1
	var folders := Array(DirAccess.get_directories_at(dir))
	folders.sort()
	for folder: String in folders:
		var parts := {}
		for f in DirAccess.get_files_at(dir.path_join(folder)):
			parts[f.get_slice(".", 0)] = dir.path_join(folder).path_join(f)
			count += 1
		if not parts.is_empty():
			layer.chunks[layer.key(folder)] = parts
			layer.names[layer.key(folder)] = folder.to_upper()
	if above:
		_above.append(layer)
	else:
		_below.append(layer)
	version += 1
	_check_sim(layer, layer.names.keys())
	return count


## Plugin `owner` gives file `file` of the game folder from code (above everything before it).
static func add_bytes(owner: PluginInfo, file: String, bytes: PackedByteArray) -> void:
	var layer := _memory_layer(owner)
	layer.files[layer.key(file)] = bytes
	layer.names[layer.key(file)] = file.to_upper()
	version += 1
	_check_sim(layer, [layer.key(file)])


## Plugin `owner` gives chunk `chunk` of resource file `file` from code.
static func add_chunk(owner: PluginInfo, file: String, chunk: String, bytes: PackedByteArray) -> void:
	var layer := _memory_layer(owner)
	var parts: Dictionary = layer.chunks.get(layer.key(file), {})
	parts[chunk] = bytes
	layer.chunks[layer.key(file)] = parts
	layer.names[layer.key(file)] = file.to_upper()
	version += 1
	_check_sim(layer, [layer.key(file)])


## Plugin `owner`'s layers gone, above and below, its files from code too (switched off,
## PluginHost.switch): its cars leave the car menus.
static func remove_plugin(owner: PluginInfo) -> void:
	var before := _above.size() + _below.size()
	_above = _above.filter(func(l: Layer) -> bool: return l.owner != owner)
	_below = _below.filter(func(l: Layer) -> bool: return l.owner != owner)
	if _above.size() + _below.size() != before or _memory.has(owner.id):
		_memory.erase(owner.id)
		version += 1


## Every plugin layer gone (PluginHost.shutdown); the cars/ folders stay.
static func clear_plugins() -> void:
	_above.clear()
	_below = _below.filter(func(l: Layer) -> bool: return l.owner == null)
	_memory.clear()
	version += 1


## The levels, top first: the above layers (the last loaded first), null for the game folder, then
## the below layers.
static func _levels() -> Array:
	var out: Array = []
	for i in range(_above.size() - 1, -1, -1):
		out.append(_above[i])
	out.append(null)
	out.append_array(_below)
	return out


## Where `level` has `path`'s file whole (a path or the bytes), null when it has not.
static func _whole(level: Variant, path: String) -> Variant:
	if level == null:
		return path if FileAccess.file_exists(path) else null
	var layer: Layer = level
	return layer.files.get(layer.key(path.get_file()))


## `level`'s chunks of `path`'s file: chunk id -> a path or the bytes.
static func _chunks(level: Variant, path: String) -> Dictionary:
	if level == null:
		return {}
	var layer: Layer = level
	return layer.chunks.get(layer.key(path.get_file()), {})


static func _bytes(src: Variant) -> PackedByteArray:
	return src if src is PackedByteArray else FileAccess.get_file_as_bytes(str(src))


static func _memory_layer(owner: PluginInfo) -> Layer:
	if _memory.has(owner.id):
		return _memory[owner.id]
	var layer := Layer.new()
	layer.owner = owner
	_memory[owner.id] = layer
	_above.append(layer)
	return layer


## The files of a car, a driver or the track pieces that are there without plugins whose race data
## the plugin's layer changes (what the race reads with every level differs from what it reads
## without the plugins' layers and from what it reads without this one): its owner is then a sim
## plugin. A driver is OPP<n>.RES or OPP<n>.PRE, whichever OpponentData picks.
static func _check_sim(layer: Layer, keys: Array) -> void:
	if root == "" or layer.owner == null or not layer.owner.sim_reason.is_empty():
		return
	for k: String in keys:
		var name := str(layer.names.get(k, k)).to_upper()
		if _race_kind(name) == "":
			continue
		var vanilla: Array = _vanilla_levels(func() -> Array: return _race_data(name))
		if vanilla.is_empty():
			continue  # a new car or driver
		var now := _race_data(name)
		if now == vanilla or _without(layer, func() -> Array: return _race_data(name)) == now:
			continue
		layer.owner.sim_reason = "changes the race data of %s" % name.get_basename()
		return


## "car", "track" or "driver" for a file the race reads, else "".
static func _race_kind(name: String) -> String:
	if _car_id(name) != "":
		return "car"
	if name == "GAME.PRE":
		return "track"
	if name.begins_with("OPP") and (name.ends_with(".RES") or name.ends_with(".PRE")) and name.substr(3, name.length() - 7).is_valid_int():
		return "driver"
	return ""


## What the race reads of file `name` with the levels as they are: a car's "simd", GAME.PRE's
## "wall" and "plan", a driver's sped and path and the 256 bytes from sped on in its memory
## (OpponentData); [] when there is none.
static func _race_data(name: String) -> Array:
	match _race_kind(name):
		"car", "track":
			var path := root.path_join(name)
			if not exists(path):
				return []
			var res := load_res(path)
			if res == null:
				return []
			if name == "GAME.PRE":
				return [res.chunks.get("wall", PackedByteArray()), res.chunks.get("plan", PackedByteArray())]
			return [res.chunks.get("simd", PackedByteArray())]
		"driver":
			var o := OpponentData.load_driver(root, name.substr(3, name.length() - 7).to_int())
			if o == null:
				return []
			var window := o.memory.slice(o.sped_at, o.sped_at + 256) if o.sped_at >= 0 else PackedByteArray()
			return [o.sped, o.path, window, o.path_at >= 0 and BtoVm.OPPONENT_MEMORY + o.memory.size() < 0x3FFE]
	return []


## `f` called with only the game folder and the cars/ folders.
static func _vanilla_levels(f: Callable) -> Array:
	var above := _above
	var below := _below
	_above = []
	_below = below.filter(func(l: Layer) -> bool: return l.owner == null)
	var out: Array = f.call()
	_above = above
	_below = below
	return out


## `f` called without `layer`.
static func _without(layer: Layer, f: Callable) -> Array:
	var above := _above
	var below := _below
	_above = above.filter(func(l: Layer) -> bool: return l != layer)
	_below = below.filter(func(l: Layer) -> bool: return l != layer)
	var out: Array = f.call()
	_above = above
	_below = below
	return out


static func _norm(dir: String) -> String:
	return dir.simplify_path().trim_suffix("/")
