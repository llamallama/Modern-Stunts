class_name StuntsPlugin
extends RefCounted
## The base of every plugin's entry script (plugin.cfg's `entry`, see PluginInfo). PluginHost makes
## one object of it per launch when the plugin is on, in load order (dependencies first), once the
## screen and the sound are up and before the menus are made. A plugin never edits the game's files:
## it adds to or replaces entries of the core's registries (tables such as Menus.screens,
## Menus.menu_buttons, Menus.options_buttons) and joins its hooks. It stays a plain object: no node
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
##   _menus_ready(menus)     AWAIT: the menus made, before the title: their registries and config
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
## stay while the game runs (a plugin that fails keeps them). Changing the race data of a car,
## driver or the track pieces there without plugins (a "simd", GAME.PRE's "wall" / "plan", an OPP
## file) makes the plugin a sim plugin (PluginInfo.sim_reason). load_sprite makes a 2D picture of
## the game's palette from an image file (Menus.main_picture, a dialog's background ...).
## Options: plugin.cfg's [options] (PluginInfo) or declare_option (while the plugin is loaded),
## shown on its settings screen (the Plugins page's Settings); get_option without a default gives
## the declared one.
## Logs: log_info, log_warning and log_error put "[<id>] " before the text (tag). A plugin that
## cannot work calls fail(why): the host takes it out and the Plugins page says why.
##
## Views and sound (before the first race, in _plugin_loaded or _menus_ready; pass info.id as owner):
## game.views (ViewRegistry): the race's picture entries replaced or wrapped (sky_view, hud, dashboard,
## track_scenery, car_view, debris_view, track_mesh, shape_mesh, lighting; the two renderers draw the
## menus' 3D too), models per track element and terrain id, cameras after the original's four,
## post-process passes. game.sounds (SoundRegistry): sound cards for the Options menu, sound event
## kinds, their listeners and emit, streams, the card's effects and notes on the card's own voices
## mixed over the game's sound. None of it reaches the simulation.
##
## Simulation (host.sim, SimRegistry; feature "sim"): replace_routine / wrap_routine a ported routine
## (SimRegistry.ROUTINES has each one's args and what it reads and writes), add_entity_kind and
## add_attachment_kind (the race's SimPlugins spawns and attaches them), register_sim_state for an
## object whose variables rewinds and Restart keep. Any of these makes the plugin a sim plugin: its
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


## A file of this plugin by its path relative to plugin.cfg's folder.
func path(relative: String) -> String:
	return info.dir.path_join(relative)


## This plugin's option `key` from user://settings.cfg ([plugin.<id>]), else `default` (without one
## the declared default).
func get_option(key: String, default: Variant = null) -> Variant:
	if default == null:
		default = info.option_spec(key).get("default")
	return game.settings.plugin_option(info.id, key, default)


## Declares option `key` for the settings screen: spec {"type": "bool" | "choice" | "int" | "key",
## "label", "default", "choices" or "min", "max", "step"} (PluginInfo); false, with a warning, when
## it cannot be. It is there while the plugin is loaded: a plugin that is off runs no code, so its
## settings screen then shows plugin.cfg's [options] only.
func declare_option(key: String, spec: Dictionary) -> bool:
	var why := info.add_option(key, spec)
	if why != "":
		log_warning("option %s %s; left out" % [key, why])
	return why == ""


## This plugin's option `key` set and saved.
func set_option(key: String, value: Variant) -> void:
	game.settings.set_plugin_option(info.id, key, value)


## Joins hook `hook_name` (PluginHost.HOOKS) with `fn` at `order` (lower runs first); false, with a
## warning, when there is no such hook.
func add_hook(hook_name: String, fn: Callable, order := 0) -> bool:
	return host.add_hook(hook_name, fn, order, info.id)


func remove_hook(hook_name: String, fn: Callable) -> void:
	host.remove_hook(hook_name, fn)


## Routine `routine` (SimRegistry.ROUTINES) replaced by `fn` (its args, returns its result).
func replace_routine(routine: String, fn: Callable, order := 0) -> bool:
	return host.sim.replace(routine, fn, order, info.id)


## Routine `routine` wrapped by `fn` (its args, then the original as a Callable of them).
func wrap_routine(routine: String, fn: Callable, order := 0) -> bool:
	return host.sim.wrap(routine, fn, order, info.id)


## An entity kind for the race (SimRegistry.add_entity_kind: radius, damage, ttl, once, tick, hit, node).
func add_entity_kind(kind: String, spec: Dictionary) -> bool:
	return host.sim.add_entity_kind(kind, spec, info.id)


## A car attachment kind (SimRegistry.add_attachment_kind: mount, radius, damage, once, tick, hit, node).
func add_attachment_kind(kind: String, spec: Dictionary) -> bool:
	return host.sim.add_attachment_kind(kind, spec, info.id)


## `object`'s script variables kept by the race's state copies (rewinds, replay jumps, Restart).
func register_sim_state(object: Object) -> void:
	host.sim.register_state(object, info.id)


## Publishes `object` as service `id` for the other plugins (PluginHost.provide).
func provide(id: String, object: Object) -> bool:
	return host.provide(id, object, info.id)


## Another plugin's service `id`, null when none provides it.
func service(id: String) -> Object:
	return host.service(id)


## This plugin's own folder for its files (user://plugin_data/<id>/, a temporary one in a scripted
## launch), made when first asked for; "" when there is none.
func data_dir() -> String:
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
	host.fail(info, why)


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


## A path relative to plugin.cfg's folder; a res://, user:// or absolute one as it is.
func _resolve(file: String) -> String:
	return file if file.is_absolute_path() else path(file)
