class_name StuntsPlugin
extends RefCounted
## The base of every plugin's entry script (plugin.cfg's `entry`, see PluginInfo). PluginHost makes
## one object of it per launch when the plugin is on, in load order (dependencies first), once the
## screen and the sound are up and before the menus are made. A plugin never edits the game's files:
## it adds to or replaces entries of the core's registries (tables such as Menus.screens,
## Menus.menu_buttons, Menus.options_buttons, Menus.display_options) and joins its hooks. It stays a plain object: no node
## of its own, no frame callback but the hooks.
##
## Hooks (PluginHost.HOOKS, each with its kind and arguments): a method named "_" + a hook's name
## joins that hook at order 0, unless _plugin_loaded joined it with add_hook already (that order
## kept); add_hook joins with another order or callable. Each hook runs its
## callables by order, then load order. A CALL or FILTER hook's callable returns at once (no await);
## a FILTER's gets the value first and returns it, changed or as it was. Hooks of the race's
## simulation run at its fixed 20 Hz tick and stay deterministic (no clock, no unseeded randomness,
## nothing read from the screen or the frame rate), so a replay plays the same with them.
##   _plugin_loaded()        right after the object is made: host, info and game are there (the
##                           options through get_option / set_option), with game.settings,
##                           game.sound (and its menu screen) up; no Menus yet
##   _menus_ready(menus)     AWAIT: the menus made, before the title (or at once when switched on
##                           live, the menus there): their registries and config
##   _plugin_unloading()     switched off live on the Plugins page: let go of what the host does not
##                           hold (a signal connected, a node of its own, a rumble); the host then takes
##                           every registry entry it owns away and lets the object go (PluginHost);
##                           its script stays loaded (Godot's cache), so static vars keep their values
##                           when it is switched on again (set them in _plugin_loaded) and an edited
##                           script may be read again only at the next launch (plugin.cfg at once)
##   _game_quit()            CALL: the game about to quit, once: save here
##   _race_scene(scene), _race_frame(frame)
##                           CALL: a race's scene built, each picture drawn (PluginViews: nodes of
##                           its own in the 3D scene and 2D overlays, the interpolated cars, the camera)
##   _menu_song(song)        FILTER: a menu song's names, or a stream to play instead (SoundRegistry)
##   _race_start(race), _race_restart(race), _race_resume(race), _race_end(race), _replay_start(race)
##                           CALL notifications with a read-only Dictionary about the race
##                           (PluginHost.HOOKS has its keys); nothing done there changes the race
##   _input_frame(input, delta), _action_pressed(action), _action_released(action)
##                           CALL: each frame's input (InputRouter, game.input: add_action in
##                           _plugin_loaded, held, just_pressed, set_held / press for a device)
##   _race_input(input, tick) FILTER: the player's input byte for each race tick; changing it makes
##                           the launch count as a sim plugin's (no high scores)
##   _sim_reset(race), _sim_before_player(race), _sim_after_opponent(race), _sim_after_camera(race),
##   _sim_tick_end(race)     CALL in the race's fixed tick (SimPlugins), the race (Race: its cars,
##                           state, state.plugin_bits) to read and change; joining one makes a sim plugin
##   _car_data(data, car_id, role) FILTER: a race's car values (CarData) as loaded; a change is sim
##   _track_point(hit, pos, prev) CALL: each build_track_object result, which it may change (sim)
##   _sim_event(event)       CALL: read-only events after each tick (SimPlugins.EVENTS)
##
## Assets: a plugin's files are not imported by Godot (a folder, or an archive's raw files), so
## load() does not read them; the loaders here do, by a path relative to plugin.cfg's folder (or a
## res://, user:// or absolute one): read_bytes, read_text, read_json, load_image, load_texture,
## load_sound (.wav, .ogg, .mp3), load_scene (.gltf, .glb); image_from_buffer and sound_from_buffer
## decode bytes. Each returns null ("" for text) with a tagged warning when the file cannot be read.
## Game files (GameFiles): plugin.cfg's `data` folders go above the original's files and its
## `data_below` ones below, before _plugin_loaded; add_data adds another folder, add_file and
## add_chunk give a whole file or one chunk of a resource file from code (above); game_file reads a
## game file as the levels give it (the original's under the plugins'), game_res as a ResFile. They
## stay while the plugin is on (a plugin that fails keeps them; switched off, they go). Changing the race data of a car,
## driver or the track pieces there without plugins (a "simd", GAME.PRE's "wall" / "plan", an OPP
## file) makes the plugin a sim plugin (PluginInfo.sim_reason). load_sprite makes a 2D picture of
## the game's palette from an image file (Menus.main_picture, a dialog's background ...).
## Cars: cars lists every car there (id, names, the plugin that added it); copy_car makes a new car
## of an existing one's files under a new id; repaint_car and recolor_car change its shape's
## materials (CarPaint: by part, by paint job; new colours with CarPaint.add_color).
## Options: plugin.cfg's [options] (PluginInfo) or declare_option (while the plugin is loaded),
## shown on its settings screen (the Plugins page's Settings); get_option without a default gives
## the declared one. An option that changes the race ("race", by default every one but a key binding
## of a sim or track plugin or one with track pieces) is recorded in the replays made with it and
## played back with them, and a piece plugin's in the .TRX of a track with its pieces, whose races
## use the track's values.
## Logs: log_info, log_warning and log_error put "[<id>] " before the text (tag). A plugin that
## cannot work calls fail(why): the host takes it out and the Plugins page says why.
##
## Switching (PluginHost.switch): the Plugins page loads and unloads a plugin live. Every entry it put
## in a registry is its own (the owner it gave, else the plugin whose code ran: PluginHost.acting) and
## goes with it, what it changed in the menus' tables (Menus.screens, options_buttons ...) is put back;
## anything else it made (a signal connection, a node, a timer) is _plugin_unloading's to undo.
## Views and sound (before the first race, in _plugin_loaded or _menus_ready; pass info.id as owner):
## game.views (ViewRegistry): the race's picture entries replaced or wrapped (sky_view, hud, dashboard,
## track_scenery, car_view, debris_view, track_mesh, shape_mesh, lighting; the two renderers draw the
## menus' 3D too), models per track element and terrain id, cameras after the original's four,
## post-process passes, pictures (set_picture: a 2D shape drawn sharper in the menus and on the horizon). game.sounds (SoundRegistry): sound cards for the Options menu, sound event
## kinds, their listeners and emit, streams, the card's effects and notes on the card's own voices
## mixed over the game's sound. None of it reaches the simulation.
##
## Track pieces (host.track, TrackRegistry; feature "track_pieces"): add_piece in _plugin_loaded, a
## piece standing on an original stand-in of its footprint; a race on a track with one records the
## plugin and its race options in its replays and enters no high score table.
## Simulation (host.sim, SimRegistry; feature "sim"): replace_routine / wrap_routine a ported routine
## (SimRegistry.ROUTINES has each one's args and what it reads and writes; unjoin_routine takes one
## off again outside a race), add_entity_kind and
## add_attachment_kind (the race's SimPlugins spawns and attaches them), register_sim_state for an
## object whose variables rewinds and Restart keep, drive_opponent for a second player in the
## opponent's car (with set_split_screen to draw such a race twice, feature "split_screen"). Any of
## these but set_split_screen makes the plugin a sim plugin: its
## races enter no high score table, and replays made with it record its id and version (a sidecar
## beside the .RPL) and are refused without it. Plugin actions that change the race read
## race.state.plugin_bits (bit game.input.plugin_bit(action)), never the keys, so replays play them back;
## an action that changes nothing in the race is added with "cosmetic": true.

## The plugin host (PluginHost): the other plugins (host.loaded), has_hook, has_feature, service.
var host: PluginHost
## This plugin's manifest (PluginInfo): id, name, version, dir ...
var info: PluginInfo
## The program (Game): its sound, settings and plugins.
var game: Game


func _plugin_loaded() -> void:
	pass


## Switched off live (the Plugins page): undo what the host does not know of (see the header).
func _plugin_unloading() -> void:
	pass


## A file of this plugin by its path relative to plugin.cfg's folder.
func path(relative: String) -> String:
	return info.dir.path_join(relative)


## This plugin's option `key` from user://settings.cfg ([plugin.<id>]), else `default` (without one
## the declared default). An option that changes the race (PluginInfo.affects_race) gives a value
## the option takes (PluginInfo.fit_value: an int clamped, else the default for one it does not),
## and during a race the race's (PluginHost.race_option: a replay's recorded one while it plays, else
## the one at the race's start, the track's .TRX's for a piece plugin, so a set_option then changes
## the next race), the settings untouched.
## Without a Game (a headless check) the default.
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
	return PluginInfo.fit_value(spec, v) if not spec.is_empty() and info.affects_race(spec) else v


## Declares option `key` for the settings screen: spec {"type": "bool" | "choice" | "int",
## "label", "default", "choices" or "min", "max", "step"} (PluginInfo); false, with a warning, when
## it cannot be. It is there while the plugin is loaded: a plugin that is off runs no code, so its
## settings screen then shows plugin.cfg's [options] only.
func declare_option(key: String, spec: Dictionary) -> bool:
	var why := info.add_option(key, spec)
	if why != "":
		log_warning("option %s %s; left out" % [key, why])
	return why == ""


## This plugin's option `key` set and saved (nothing without a Game).
func set_option(key: String, value: Variant) -> void:
	if game != null and game.settings != null:
		game.settings.set_plugin_option(info.id, key, value)


## Joins hook `hook_name` (PluginHost.HOOKS) with `fn` at `order` (lower runs first); false, with a
## warning, when there is no such hook.
func add_hook(hook_name: String, fn: Callable, order := 0) -> bool:
	if _switched_off("add_hook"):
		return false
	return host.add_hook(hook_name, fn, order, info.id)


func remove_hook(hook_name: String, fn: Callable) -> void:
	if _switched_off("remove_hook"):
		return
	host.remove_hook(hook_name, fn)


## Routine `routine` (SimRegistry.ROUTINES) replaced by `fn` (its args, returns its result).
func replace_routine(routine: String, fn: Callable, order := 0) -> bool:
	if _switched_off("replace_routine"):
		return false
	return host.sim.replace(routine, fn, order, info.id)


## Routine `routine` wrapped by `fn` (its args, then the original as a Callable of them).
func wrap_routine(routine: String, fn: Callable, order := 0) -> bool:
	if _switched_off("wrap_routine"):
		return false
	return host.sim.wrap(routine, fn, order, info.id)


## Layer `fn` (replace_routine's or wrap_routine's) taken off routine `routine`, for a plugin that
## changes the race only while an option says so: outside a race (the next one goes without it). With
## no layer, kind, state or sim hook of it left and a routine its sim_reason, it is no sim plugin again.
func unjoin_routine(routine: String, fn: Callable) -> bool:
	if _switched_off("unjoin_routine") or not host.sim.unjoin(routine, fn):
		return false
	host.unmark_sim(info.id)
	return true


## An entity kind for the race (SimRegistry.add_entity_kind: radius, damage, ttl, once, ignore_owner,
## tick, hit, node, update).
func add_entity_kind(kind: String, spec: Dictionary) -> bool:
	if _switched_off("add_entity_kind"):
		return false
	return host.sim.add_entity_kind(kind, spec, info.id)


## A car attachment kind (SimRegistry.add_attachment_kind: mount, radius, damage, once, tick, hit, node).
func add_attachment_kind(kind: String, spec: Dictionary) -> bool:
	if _switched_off("add_attachment_kind"):
		return false
	return host.sim.add_attachment_kind(kind, spec, info.id)


## Track piece `piece_name` (TrackRegistry.add_piece: stand_in, label, category, icon, model, point,
## path, solids): placed in the editor's plugin pages, kept in a .TRX beside the .TRK, which holds the stand-in.
func add_piece(piece_name: String, spec: Dictionary) -> bool:
	if _switched_off("add_piece"):
		return false
	return host.track.add_piece(piece_name, spec, info.id)


## `object`'s script variables kept by the race's state copies (rewinds, replay jumps, Restart).
func register_sim_state(object: Object) -> void:
	if _switched_off("register_sim_state"):
		return
	host.sim.register_state(object, info.id)


## The opponent's car driven by a second player (SimRegistry.drive_opponent), when the opponent menu's
## `entry` for it ({"label", "text", "stand_in"}) is picked: `fn`(race) -> its input byte for each
## racing tick, from race.state.plugin_bits.
func drive_opponent(fn: Callable, entry := {}) -> bool:
	return host.sim.drive_opponent(fn, info.id, entry)


## A race with a second player drawn split (ViewRegistry.set_split): `layout` "rows" (above and below),
## "columns" (side by side) or "" (not split), the second view's camera actions `keys` (action -> "c",
## "d", "t", "1"-"4"). Nothing without a Game.
func set_split_screen(layout: String, keys := {}) -> bool:
	if game == null or game.views == null:
		return false
	return game.views.set_split(layout, keys, info.id)


## Publishes `object` as service `id` for the other plugins (PluginHost.provide).
func provide(id: String, object: Object) -> bool:
	if _switched_off("provide"):
		return false
	return host.provide(id, object, info.id)


## Another plugin's service `id`, null when none provides it.
func service(id: String) -> Object:
	if _switched_off("service"):
		return null
	return host.service(id)


## This plugin's own folder for its files (user://plugin_data/<id>/, a temporary one in a scripted
## launch), made when first asked for; "" when there is none.
func data_dir() -> String:
	if _switched_off("data_dir"):
		return ""
	return host.data_dir(info.id)


## The folder `relative` (to plugin.cfg's) as a layer of game files above the original's, or below
## them (`below`: only what the game folder lacks). Returns the files and chunks it gives.
func add_data(relative := "data", below := false) -> int:
	return GameFiles.add_folder(info, _resolve(relative), not below)


## Game file `file` (such as "CARNEWC.RES") given from code, above the original's.
func add_file(file: String, bytes: PackedByteArray) -> void:
	GameFiles.add_bytes(info, file, bytes)


## Chunk `chunk` (such as "edes") of resource file `file` given from code, above the original's.
func add_chunk(file: String, chunk: String, bytes: PackedByteArray) -> void:
	GameFiles.add_chunk(info, file, chunk, bytes)


## Game file `file`'s bytes as the levels give it now (empty when none has it); a resource file
## with single chunks in some layer as the plain archive of its chunks (GameFiles.bytes).
func game_file(file: String) -> PackedByteArray:
	return GameFiles.bytes(game.data_dir().path_join(file))


## Resource file `file` of the game as the levels give it now, null when none has it.
func game_res(file: String) -> ResFile:
	var p := game.data_dir().path_join(file)
	return ResFile.load_file(p) if GameFiles.exists(p) else null


## Every car the game has now (StuntsData.car_ids: the game folder's, the cars/ folders' and those of
## the plugins loaded so far), sorted by id: one Dictionary each: id (four letters, upper case as the
## files have it), name (CAR<id>.RES's gnam), short_name (gsna), source ("game", "cars" or "plugin":
## who gives its CAR<id>.RES, GameFiles.giver) and plugin (the id of the plugin that added it, "" for
## the others).
func cars() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir := game.data_dir()
	for id in StuntsData.car_ids(dir):
		var car_dir := StuntsData.car_dir(dir, id)
		var file := car_dir.path_join("CAR%s.RES" % id)
		var from := GameFiles.giver(file) if car_dir == dir else {"source": "cars", "plugin": ""}
		var res := ResFile.load_file(file) if GameFiles.exists(file) else null
		out.append({"id": id, "name": _text(res, "gnam"), "short_name": _text(res, "gsna"),
			"source": from.get("source", "game"), "plugin": from.get("plugin", "")})
	return out


## Car `from` copied as the new car `to` (four letters), above the original's from this plugin, with
## every file a car has: CAR<to>.RES (its race data as `from`'s; a new car, so not a sim plugin),
## ST<to> (.P3S, or .3SH as a cars/ car has it, and its .H3D model when there is one: repaint_car
## does not reach that), STDA<to> and STDB<to> (.PVS or .VSH: the cockpit). `texts` sets CAR<to>.RES's
## name (key name: gnam), short name (short_name: gsna) and car-menu text (text: edes, its lines
## ended by "]"). False, with a warning, when `from` has no CAR or ST file or `to` is not four
## letters or is a car already there.
func copy_car(from: String, to: String, texts := {}) -> bool:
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


## Car `id`'s shape (ST<id>.P3S or .3SH) repainted: in each chunk named in `chunks` (default every
## car* one: car0-car2, the menu's, the race's and the far one; not the crash pieces exp0-exp3) each
## primitive's materials become what `fn(prim) -> PackedByteArray` returns (CarPaint.repaint: prim
## has index, type, flags, materials one per paint job, part), given above as chunks from this
## plugin. The number of primitives changed in all; -1, with a warning, when the car has no shape.
func repaint_car(id: String, fn: Callable, chunks := PackedStringArray()) -> int:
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


## Car `id`'s materials of `map` (old -> new, a new one from CarPaint.add_color) changed on its shape's
## primitives of `part` (CarPaint.PARTS: "paint" the body colour, "trim", "lights", "wheels" ...) in
## paint job `paint` (-1: every one); the number of primitives changed, -1 without a shape.
func recolor_car(id: String, map: Dictionary, part := "paint", paint := -1) -> int:
	return repaint_car(id, CarPaint.recolor_fn(map, part, paint))


## The image file as a 2D picture in the game's palette (each pixel the nearest colour, see-through
## below half alpha), placed at (x, y); null when it cannot be read.
func load_sprite(file: String, x := 0, y := 0) -> StuntsSprite:
	var image := load_image(file)
	if image == null:
		return null
	return StuntsSprite.from_image(image, game.palette(), x, y)


## This plugin cannot work (`why`, such as "no horn.wav"): taken out, its hooks and services gone,
## the Plugins page shows why. Its object and what it already put in the core's registries stay.
func fail(why: String) -> void:
	if _switched_off("fail (%s)" % why):
		return
	host.fail(info, why)


## True, with a warning, when this plugin's code runs after it was switched off (host null: a timer,
## a signal or an object of it left behind); the host-using calls then do nothing.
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


## The image file (.png, .jpg, .jpeg, .webp, .bmp, .tga, .svg, .ktx), null when it cannot be read.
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


## The sound file (.wav, .ogg Vorbis, .mp3), looping from its start when `loop`; null when it cannot
## be read.
func load_sound(file: String, loop := false) -> AudioStream:
	var bytes: Variant = read_bytes(file)
	if bytes == null:
		return null
	var stream := sound_from_buffer(bytes, file.get_extension(), loop)
	if stream == null:
		log_warning("%s is not a sound it can read" % _resolve(file))
	return stream


## The glTF scene file (.gltf with its files beside it, or .glb) as a new node tree, null when it
## cannot be read. The caller owns it (frees it, or adds it where a view hook allows).
func load_scene(file: String) -> Node:
	var p := _resolve(file)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(p, state)
	if err != OK:
		log_warning("cannot read the glTF scene %s (error %d)" % [p, err])
		return null
	return doc.generate_scene(state)


## An image from a file's bytes by its extension; null when it cannot be decoded.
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


## A sound from a file's bytes by its extension (wav, ogg, mp3), looping from its start when `loop`;
## null when it cannot be decoded.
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


## A path relative to plugin.cfg's folder; a res://, user:// or absolute one as it is.
func _resolve(file: String) -> String:
	return file if file.is_absolute_path() else path(file)
