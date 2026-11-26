class_name StuntsPlugin
extends RefCounted
## The base of every plugin's entry script: a plain object made each time the
## plugin is switched on, no node of its own (guide: docs/plugins/; hooks.md).

## The plugin host: the other plugins (host.loaded), has_hook, has_feature.
var host: PluginHost
## This plugin's manifest (PluginInfo): id, name, version, dir ...
var info: PluginInfo
## The program (Game): its sound, settings and plugins.
var game: Game


func _plugin_loaded() -> void:
	pass


## Switched off live: undo what the host does not track (signals, nodes).
func _plugin_unloading() -> void:
	pass


## A file of this plugin by its path relative to plugin.cfg's folder.
func path(relative: String) -> String:
	return info.dir.path_join(relative)


## Option `key` from the settings, else `default` (else the declared one); a
## race option gives the race's recorded value during a race (options.md).
func get_option(key: String, default: Variant = null) -> Variant:
	if info == null:
		return default
	var spec := info.option_spec(key)
	if default == null:
		default = spec.get("default")
	if host != null:
		var recorded := host.race_option(info.id, key)
		if not recorded.is_empty():
			return recorded[0]
	var v: Variant = default
	if game != null and game.settings != null:
		v = game.settings.plugin_option(info.id, key, default)
	return PluginInfo.fit_value(spec, v) if not spec.is_empty() else v


## Option `key` as [options] declares one (plugin-cfg.md), only while loaded;
## false, with a warning, when `spec` is invalid.
func declare_option(key: String, spec: Dictionary) -> bool:
	if _switched_off("declare_option"):
		return false
	var why := info.add_option(key, spec)
	if why != "":
		log_warning("option %s %s; left out" % [key, why])
	return why == ""


## This plugin's option `key` set and saved; option_changed runs when the
## value is another (PluginHost.set_option).
func set_option(key: String, value: Variant) -> void:
	if _switched_off("set_option"):
		return
	host.set_option(info.id, key, value)


## Joins hook `hook_name` with `fn` at `order` (lower runs first); false, with
## a warning, when there is no such hook.
func add_hook(hook_name: String, fn: Callable, order := 0) -> bool:
	if _switched_off("add_hook"):
		return false
	return host.add_hook(hook_name, fn, order, info.id)


func remove_hook(hook_name: String, fn: Callable) -> void:
	if _switched_off("remove_hook"):
		return
	host.remove_hook(hook_name, fn)


## Routine `routine` replaced by `fn` (its args, returns its result).
func replace_routine(routine: String, fn: Callable, order := 0) -> bool:
	if _switched_off("replace_routine"):
		return false
	return host.sim.replace(routine, fn, order, info.id)


## Routine `routine` wrapped by `fn` (its args, then the original as Callable).
func wrap_routine(routine: String, fn: Callable, order := 0) -> bool:
	if _switched_off("wrap_routine"):
		return false
	return host.sim.wrap(routine, fn, order, info.id)


## Layer `fn` taken off `routine` outside a race; with no sim join left, the
## plugin stops being a sim plugin (options.md).
func unjoin_routine(routine: String, fn: Callable) -> bool:
	if _switched_off("unjoin_routine") or not host.sim.unjoin(routine, fn):
		return false
	host.unmark_sim(info.id)
	return true


## An entity kind for the race (spec keys in simulation.md).
func add_entity_kind(kind: String, spec: Dictionary) -> bool:
	if _switched_off("add_entity_kind"):
		return false
	return host.sim.add_entity_kind(kind, spec, info.id)


## A car attachment kind (spec keys in simulation.md).
func add_attachment_kind(kind: String, spec: Dictionary) -> bool:
	if _switched_off("add_attachment_kind"):
		return false
	return host.sim.add_attachment_kind(kind, spec, info.id)


## Track piece `piece_name` for the editor's plugin pages; tracks keep it in a
## .TRX beside the .TRK's stand-in (spec keys in track-pieces.md).
func add_piece(piece_name: String, spec: Dictionary) -> bool:
	if _switched_off("add_piece"):
		return false
	return host.track.add_piece(piece_name, spec, info.id)


## `object`'s variables kept by the race's state copies (rewinds, Restart).
func register_sim_state(object: Object) -> void:
	if _switched_off("register_sim_state"):
		return
	host.sim.register_state(object, info.id)


## The opponent driven by `fn`(race) -> input byte per tick (from plugin_bits)
## when the opponent menu's `entry` is picked (keys in simulation.md).
func drive_opponent(fn: Callable, entry := {}) -> bool:
	if _switched_off("drive_opponent"):
		return false
	return host.sim.drive_opponent(fn, info.id, entry)


## The race views put in the window by `make`(view: TrackView) -> a Control
## holding it, or null for the view alone.
func set_race_container(make: Callable) -> bool:
	if _switched_off("set_race_container") or game == null or game.views == null:
		return false
	return game.views.set_race_container(make, info.id)


## The dashboard the game builds is `make`() -> a Dashboard of your own
## subclass, which the game's dashboard entry fills; Callable() lets it go.
func set_dashboard_base(make: Callable) -> bool:
	if _switched_off("set_dashboard_base") or game == null or game.views == null:
		return false
	return game.views.set_dashboard_base(make, info.id)


## The race drawings' shading stage {code, ground} (docs/plugins/views.md).
func set_shading(stage: Dictionary) -> bool:
	if _switched_off("set_shading") or game == null or game.views == null:
		return false
	return game.views.set_shading(stage, info.id)


## Takes this plugin's shading stage out of the drawings at once.
func remove_shading() -> void:
	if game != null and game.views != null:
		game.views.remove_shading(info.id)


## Publishes `object` as service `id` for the other plugins.
func provide(id: String, object: Object) -> bool:
	if _switched_off("provide"):
		return false
	return host.provide(id, object, info.id)


## Another plugin's service `id`, null when none provides it.
func service(id: String) -> Object:
	if _switched_off("service"):
		return null
	return host.service(id)


## This plugin's writable folder (user://plugin_data/<id>/; temporary in a
## scripted launch), made on first ask; "" when there is none.
func data_dir() -> String:
	if _switched_off("data_dir"):
		return ""
	return host.data_dir(info.id)


## Folder `relative` as game files above the original's, or `below` them (only
## what the game folder lacks); returns how many files and chunks.
func add_data(relative := "data", below := false) -> int:
	if _switched_off("add_data"):
		return 0
	return GameFiles.add_folder(info, _resolve(relative), not below)


## Game file `file` (such as "CARNEWC.RES") given above the original's.
func add_file(file: String, bytes: PackedByteArray) -> void:
	if _switched_off("add_file"):
		return
	GameFiles.add_bytes(info, file, bytes)


## Chunk `chunk` (such as "edes") of resource file `file`, above the original's.
func add_chunk(file: String, chunk: String, bytes: PackedByteArray) -> void:
	if _switched_off("add_chunk"):
		return
	GameFiles.add_chunk(info, file, chunk, bytes)


## Game file `file` as the layers give it now (empty when none has it); single
## chunks in a layer are merged into the resource file.
func game_file(file: String) -> PackedByteArray:
	if _switched_off("game_file"):
		return PackedByteArray()
	return GameFiles.bytes(game.data_dir().path_join(file))


## Resource file `file` as the layers give it now, null when none has it.
func game_res(file: String) -> ResFile:
	if _switched_off("game_res"):
		return null
	var p := game.data_dir().path_join(file)
	return ResFile.load_file(p) if GameFiles.exists(p) else null


## Every car now, by id: {id, name (gnam), short_name (gsna), source ("game",
## "cars" or "plugin"), plugin (the adding plugin's id, else "")}.
func cars() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _switched_off("cars"):
		return out
	var dir := game.data_dir()
	for id in StuntsData.car_ids(dir):
		var car_dir := StuntsData.car_dir(dir, id)
		var file := car_dir.path_join("CAR%s.RES" % id)
		var from := GameFiles.giver(file) if car_dir == dir else {"source": "cars", "plugin": ""}
		var res := ResFile.load_file(file) if GameFiles.exists(file) else null
		out.append({"id": id, "name": _text(res, "gnam"), "short_name": _text(res, "gsna"),
			"source": from.get("source", "game"), "plugin": from.get("plugin", "")})
	return out


## Car `from`'s files given as new car `to`; `texts` {name, short_name, text}
## sets gnam, gsna, edes. False, with a warning, on a bad id or no source.
func copy_car(from: String, to: String, texts := {}) -> bool:
	if _switched_off("copy_car"):
		return false
	var dir := game.data_dir()
	from = from.to_upper()
	to = to.to_upper()
	if to.length() != 4 or from.length() != 4:
		log_warning("copy_car: car ids are four letters (%s, %s)" % [from, to])
		return false
	if GameFiles.exists(dir.path_join("CAR%s.RES" % to)):
		log_warning("copy_car: car %s is there already" % to)
		return false
	var car := game_file("CAR%s.RES" % from)
	var shape := StuntsData.car_file(dir, "ST" + from, ".P3S", ".3SH")
	if car.is_empty() or not GameFiles.exists(shape):
		log_warning("copy_car: no CAR%s.RES or ST%s shape in the game files" % [from, from])
		return false
	add_file("CAR%s.RES" % to, car)
	var names := {"name": "gnam", "short_name": "gsna", "text": "edes"}
	for key: String in names:
		if texts.has(key):
			add_chunk("CAR%s.RES" % to, names[key], str(texts[key]).to_ascii_buffer())
	var files := [shape]
	for prefix in ["STDA", "STDB"]:
		files.append(StuntsData.car_file(dir, prefix + from, ".PVS", ".VSH"))
	files.append(dir.path_join("ST%s.H3D" % from))
	for f: String in files:
		if GameFiles.exists(f):
			var name := f.get_file()
			var stem := name.get_basename()
			add_file(stem.left(stem.length() - 4) + to + "." + name.get_extension(), GameFiles.bytes(f))
	return true


## Car `id`'s shape chunks (default car0-car2) repainted by CarPaint.repaint;
## the primitives changed, else -1 with a warning (no shape, plugin off).
func repaint_car(id: String, fn: Callable, chunks := PackedStringArray()) -> int:
	if _switched_off("repaint_car"):
		return -1
	var file := StuntsData.car_file(game.data_dir(), "ST" + id.to_upper(), ".P3S", ".3SH")
	var res := ResFile.load_file(file) if GameFiles.exists(file) else null
	if res == null:
		log_warning("repaint_car: car %s has no shape" % id)
		return -1
	var changed := 0
	for chunk: String in res.chunks:
		if (chunks.is_empty() and not chunk.begins_with("car")) or (not chunks.is_empty() and not chunk in chunks):
			continue
		var out := CarPaint.repaint(res.chunks[chunk], fn)
		if int(out["changed"]) > 0:
			add_chunk(file.get_file(), chunk, out["bytes"])
			changed += int(out["changed"])
	return changed


## Car `id`'s materials of `map` (old -> new) changed on `part` (CarPaint.PARTS)
## in paint job `paint` (-1: all); as repaint_car returns.
func recolor_car(id: String, map: Dictionary, part := "paint", paint := -1) -> int:
	return repaint_car(id, CarPaint.recolor_fn(map, part, paint))


## The image in the game's palette (nearest colour, see-through below half
## alpha), placed at (x, y); null when it cannot be read.
func load_sprite(file: String, x := 0, y := 0) -> StuntsSprite:
	var image := load_image(file)
	if image == null:
		return null
	return StuntsSprite.from_image(image, game.palette(), x, y)


## Takes this plugin out with its registry entries, the Plugins page showing
## `why`; what stays is in docs/plugins/lifecycle.md.
func fail(why: String) -> void:
	if _switched_off("fail (%s)" % why):
		return
	host.fail(info, why)


## True, with a warning, when code left behind (a timer, a signal) runs after
## the plugin was switched off; host calls then do nothing.
func _switched_off(call_name: String) -> bool:
	if host != null:
		return false
	log_warning("%s called after the plugin was switched off; nothing done" % call_name)
	return true


## `text` after "[<id>] ".
func tag(text: String) -> String:
	return "[%s] %s" % [info.id, text]


func log_info(text: String) -> void:
	print(tag(text))


func log_warning(text: String) -> void:
	push_warning(tag(text))


func log_error(text: String) -> void:
	push_error(tag(text))


## The file's bytes, null when it cannot be read.
func read_bytes(file: String) -> Variant:
	var p := _resolve(file)
	if not PluginHost.plugin_file_exists(p):
		log_warning("cannot read %s (no such file)" % p)
		return null
	var bytes := FileAccess.get_file_as_bytes(p)
	if bytes.is_empty() and FileAccess.get_open_error() != OK:
		log_warning("cannot read %s (error %d)" % [p, FileAccess.get_open_error()])
		return null
	return bytes


## The file as UTF-8 text, "" when it cannot be read.
func read_text(file: String) -> String:
	var bytes: Variant = read_bytes(file)
	return (bytes as PackedByteArray).get_string_from_utf8() if bytes != null else ""


## The file's JSON value, null when it cannot be read or parsed.
func read_json(file: String) -> Variant:
	var bytes: Variant = read_bytes(file)
	if bytes == null:
		return null
	var json := JSON.new()
	if json.parse((bytes as PackedByteArray).get_string_from_utf8()) != OK:
		log_warning("%s: %s at line %d" % [_resolve(file), json.get_error_message(), json.get_error_line()])
		return null
	return json.data


## The image file (png, jpg, webp, bmp, tga, svg, ktx); null when unreadable.
func load_image(file: String) -> Image:
	var bytes: Variant = read_bytes(file)
	if bytes == null:
		return null
	var image := image_from_buffer(bytes, file.get_extension())
	if image == null:
		log_warning("%s is not an image it can read" % _resolve(file))
	return image


## The image file as a texture, null when it cannot be read.
func load_texture(file: String) -> ImageTexture:
	var image := load_image(file)
	return ImageTexture.create_from_image(image) if image != null else null


## The sound file (.wav, .ogg Vorbis, .mp3), looping from its start when `loop`;
## null when it cannot be read.
func load_sound(file: String, loop := false) -> AudioStream:
	var bytes: Variant = read_bytes(file)
	if bytes == null:
		return null
	var stream := sound_from_buffer(bytes, file.get_extension(), loop)
	if stream == null:
		log_warning("%s is not a sound it can read" % _resolve(file))
	return stream


## The glTF scene (.gltf with its files beside it, or .glb) as a new node tree
## the caller owns; null when it cannot be read.
func load_scene(file: String) -> Node:
	var p := _resolve(file)
	if not PluginHost.plugin_file_exists(p):
		log_warning("cannot read the glTF scene %s (no such file)" % p)
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(p, state)
	if err != OK:
		log_warning("cannot read the glTF scene %s (error %d)" % [p, err])
		return null
	return doc.generate_scene(state)


## An image from a file's bytes by its extension; null when undecodable.
static func image_from_buffer(bytes: PackedByteArray, extension: String) -> Image:
	var image := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match extension.to_lower():
		"png":
			err = image.load_png_from_buffer(bytes)
		"jpg", "jpeg":
			err = image.load_jpg_from_buffer(bytes)
		"webp":
			err = image.load_webp_from_buffer(bytes)
		"bmp":
			err = image.load_bmp_from_buffer(bytes)
		"tga":
			err = image.load_tga_from_buffer(bytes)
		"svg":
			err = image.load_svg_from_buffer(bytes)
		"ktx":
			err = image.load_ktx_from_buffer(bytes)
	return image if err == OK else null


## A sound from a file's bytes by its extension (wav, ogg, mp3), looping when
## `loop`; null when it cannot be decoded.
static func sound_from_buffer(bytes: PackedByteArray, extension: String, loop := false) -> AudioStream:
	match extension.to_lower():
		"wav":
			var wav := AudioStreamWAV.load_from_buffer(bytes)
			if wav != null and loop:
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				wav.loop_end = int(wav.get_length() * wav.mix_rate)
			return wav
		"ogg":
			var ogg := AudioStreamOggVorbis.load_from_buffer(bytes)
			if ogg != null:
				ogg.loop = loop
			return ogg
		"mp3":
			var mp3 := AudioStreamMP3.load_from_buffer(bytes)
			if mp3 != null:
				mp3.loop = loop
			return mp3
	return null


## A resource text chunk without its 0, "" when there is none.
static func _text(res: ResFile, chunk: String) -> String:
	if res == null or not res.chunks.has(chunk):
		return ""
	return (res.chunks[chunk] as PackedByteArray).get_string_from_ascii().strip_edges()


## `file` relative to plugin.cfg's folder; res://, user:// or absolute as is.
func _resolve(file: String) -> String:
	return file if file.is_absolute_path() else path(file)
