class_name PluginHost
extends RefCounted
## Finds, orders, loads and switches the plugins (not in the original); runs
## their hooks. With none on the game is vanilla. Guide: docs/plugins/.

## The plugin API this game offers; a manifest names the one it targets.
const API_VERSION := 1
## The oldest plugin API this game still runs.
const API_OLDEST := 1
## plugin.cfg's layers. "sim" and "track" decide replays, high scores, race
## options and live switching (plugin-cfg.md); the others are labels.
const LAYERS := ["input", "menu", "data", "view", "sound", "sim", "track"]
## The hook kinds (HOOKS).
const AWAIT := "await"
const CALL := "call"
const FILTER := "filter"
## The hooks the core runs: name -> kind, args (a FILTER's value first), doc.
## `race`'s keys and end_kind's codes: docs/plugins/lifecycle.md.
const HOOKS := {
	"menus_ready": {"kind": AWAIT, "args": "menus: Menus", "doc": "the menus made, before the title: their registries and config"},
	"game_quit": {"kind": CALL, "args": "", "doc": "the game about to quit (Exit to DOS or the window closed), once: save here"},
	"race_scene": {"kind": CALL, "args": "scene: Dictionary", "doc": "a race's scene built (drive or replay): root (Node3D for its 3D nodes), camera, overlay (Callable(order) -> Control), cars (PluginViews)"},
	"race_frame": {"kind": CALL, "args": "frame: Dictionary", "doc": "each picture of a race drawn: the read-only interpolated cars, the camera, root and overlay (PluginViews.frame); view only"},
	"seat_frame": {"kind": CALL, "args": "frame: Dictionary", "doc": "each picture of a race's seat view (TrackView.add_seat_view, seat 1) drawn: its frame as race_frame's, with that view's camera, overlay and root (PluginViews.frame); view only"},
	"car_menu_frame": {"kind": CALL, "args": "frame: Dictionary", "doc": "each picture of the car menu's turning car: root (Node3D in its world for plugin nodes), camera, car (the turning Node3D), overlay (a Control over the car's picture, behind the car), seat (ViewRegistry.MENU_VIEW) and palette (MenuCar); view only"},
	"camera_changed": {"kind": CALL, "args": "camera: Dictionary", "doc": "a race's picture with another camera mode, plugin camera, followed car or dashboard than the one before: mode, plugin_camera, followed, dashboard and from_* (PluginViews)"},
	"camera_mode": {"kind": FILTER, "args": "mode: int, seat: int", "doc": "a race view's camera mode about to be set (DriveCamera.set_mode: 0 cockpit, 1 trackside, 2 chase, 3 track camera; seat 0 the race's view, 1 a seat view's): returned as it was or another of the four; view only"},
	"camera_offset": {"kind": FILTER, "args": "offset: Dictionary, seat: int, frame: Dictionary", "doc": "each picture of a race view, after the game placed its camera: {turn: Vector3 (Euler angles in radians, turned about the camera's own axes), widen: float (1 the original's view; the field of view, or a frustum's size, times it; the widen is limited so the field of view stays within Godot's 1 to 179 degrees)} returned changed or as it was; frame is as race_frame's (PluginViews.frame); view only"},
	"race_pause": {"kind": CALL, "args": "pause: Dictionary", "doc": "the race stands still (the drive left, a full replay buffer asking, a replay stopped) or moves again: paused, tick, replaying (PluginViews)"},
	"replay_jump": {"kind": CALL, "args": "jump: Dictionary", "doc": "a replay's state put at another tick (back, or forward from a later saved copy) by the replay panel or View Replay: from, to (the tick put at), restart (to 0) (PluginViews)"},
	"menu_song": {"kind": FILTER, "args": "song: Dictionary", "doc": "file_load_audiores: {song, voice, part, stream, volume_db}; other names, or stream an AudioStream played instead at volume_db (SoundRegistry)"},
	"evaluation": {"kind": FILTER, "args": "shown: Dictionary, race: Dictionary", "doc": "the evaluation screen's statistics: shown {lines ([[y, text], ...] in place of the original's), outcome, driver, table} returned changed or as it was, given race {stats, fps, opponent, race, text} (EvalScreen._evaluation)"},
	"race_start": {"kind": CALL, "args": "race: Dictionary", "doc": "a race from the menus set up, before its first tick"},
	"race_restart": {"kind": CALL, "args": "race: Dictionary", "doc": "the replay menu's Re-Start Driving: the race again from the start line"},
	"race_resume": {"kind": CALL, "args": "race: Dictionary", "doc": "the replay menu's Continue Driving: the drive goes on from the replay's tick (ticks); a race_end follows"},
	"race_end": {"kind": CALL, "args": "race: Dictionary", "doc": "the drive over (a finish, a crash, Esc, the time limit, a full replay buffer's Yes) or the demo ended; once after each race_start, race_restart and race_resume"},
	"replay_start": {"kind": CALL, "args": "race: Dictionary", "doc": "a replay set up: Load Replay, View Replay or the idle demo (demo true)"},
	"input_frame": {"kind": CALL, "args": "feed: InputFeedApi, delta: float", "doc": "each frame before the menus and the race read input: devices hold and press actions through the feed (set_held, press, move_pointer), which works only during this call"},
	"action_pressed": {"kind": CALL, "args": "action: String", "doc": "an action (InputRouter, the core's or a plugin's) came down this frame, by any key or device; none while a text box takes typing"},
	"action_released": {"kind": CALL, "args": "action: String", "doc": "an action let go this frame; none while a text box takes typing"},
	"race_input": {"kind": FILTER, "args": "input: int, tick: int", "doc": "the player's input byte for one race tick (the .RPL's: 1 accelerate, 2 brake, 4 right, 8 left, 0x10 Space, 0x20 Enter), returned changed or as it was; one that changes it makes the launch count as a sim plugin's (input_changed)", "sim_if_changed": true},
	"setting_changed": {"kind": CALL, "args": "key: String, value: Variant", "doc": "the plugin's own setting changed (its settings screen or settings.set_value), saved already; not again for the same key while its call runs"},
	# Run in the fixed tick (SimPlugins), deterministic; joining one marked `sim`
	# makes the plugin a sim plugin.
	"sim_reset": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "init_game_state: the race back at its start (a new race, Restart, a replay from tick 0), after every car's reset: attach, spawn, reset own state here"},
	"sim_before_player": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after the frame is counted, before player_op (race.state.plugin_bits: this tick's recorded plugin actions)"},
	"sim_after_opponent": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after opponent_op (after player_op without an opponent)"},
	"sim_after_camera": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after the camera's follow step (sub_2298C)"},
	"sim_tick_end": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after the debris, the entities and the attachments, before audio_carstate"},
	"car_data": {"kind": FILTER, "args": "data: CarData, car_id: String, role: String", "doc": "a race's car values (simd) just loaded, role \"player\" or \"opponent\": returned changed or as they were; one that changes them is a sim plugin", "sim_if_changed": true},
	"track_point": {"kind": CALL, "sim": true, "args": "hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i", "doc": "each build_track_object result (surface, plane, walls) for a point, which the callable may change"},
	"sim_event": {"kind": CALL, "args": "event: Dictionary", "doc": "read-only, after each tick: crash, wall, landing, finish, opponent_near, penalty, piece, contact, damage (SimPlugins.EVENTS)"},
}
## Names for `requires` and has_feature; they change without a new API version.
const FEATURES := {
	"hooks": "the AWAIT, CALL and FILTER hooks of HOOKS",
	"views": "Game.views (ViewRegistry): sky_view, hud, dashboard, track_scenery, car_view, debris_view replaced or wrapped",
	"renderers": "ViewRegistry's track_mesh and shape_mesh entries, and track models per element and terrain id",
	"lighting": "ViewRegistry's lighting entry: the race's environment, lights and the default drawings' materials",
	"race_frame": "the race_scene, race_frame and seat_frame hooks: plugin nodes in the race's 3D scene and 2D overlays (PluginViews), a seat view's too; each picture's race time, the cars' wheels, rear and front, their last respawn's tick, the dashboard's steering wheel",
	"tile_drawings": "the frame's tile_drawings: the original's drawings (node, shape, paint) of a tile's element and overlay, per view",
	"ground": "the frame's ground: the height of the ground or road under a point, from the original's probe",
	"track_path": "the frame's path (TrackMap.path: track_setup's path pieces, their tiles and links; TrackMap.guide_points: the computer driver's line through a piece) and each car's piece, next_piece, arrow, going_back the guide point it steers for and its lap (CarSim.path_piece, next_path_piece, arrow, going_back, guide_target, lap)",
	"view_events": "the camera_changed, race_pause and replay_jump notifications (PluginViews) and the camera_mode filter",
	"pictures": "ViewRegistry.set_picture: a 2D shape of the game files drawn from an image a whole number of times its size, in the menus' pictures and the race's horizon",
	"post_process": "ViewRegistry.add_pass: full-screen shader passes over the final picture, in the race, the menus or both, with the original screen's size, scale and place as uniforms",
	"cameras": "ViewRegistry.add_camera: plugin cameras after the original's four on the camera key",
	"camera_offset": "the camera_offset filter: a turn and a widening added to each race view's camera after the game placed it",
	"dashboard_base": "StuntsPlugin.set_dashboard_base: the game's dashboard built as a subclass of the plugin's, in place of a new Dashboard",
	"camera_fresh": "the frame's fresh: true in a plugin camera's place when it did not draw the picture before",
	"camera_stand_ins": "add_camera's replaces, replays and dashboard keys: a camera in an original mode's place on the camera key and its F key, a camera left out of replays, and a camera with its own dashboard switch",
	"sound_backends": "sound.add_card: sound cards on the Options menu's Sound card button",
	"plugin_sounds": "sound: event numbers, listeners and emit; streams played by handle (stopped, faded out or let out of their loop), the card's effects and notes on its voices mixed over the game's sound",
	"music": "sound.play_music, set_volume and set_paused: streams played as music, over the game's sound while the music is on, paused while it is off; a playing sound's volume changed, or the sound held and let go on",
	"menu_song": "the menu_song hook: menu songs renamed or replaced by a stream at a volume of its own, changed while it plays (sound.set_song_volume)",
	"evaluation": "the evaluation hook: the evaluation screen's statistics, outcome, driver and table",
	"lifecycle": "the game_quit, race_start, race_restart, race_resume, race_end and replay_start notifications",
	"services": "provide and service: objects plugins publish for each other",
	"assets": "files' reads and loaders: bytes, text, images, sprites, sounds, glTF scenes and scripts, from its folder or data folder, by name",
	"plugin_data": "files with FilesApi.DATA: a data folder of its own that switch-off keeps, written by name (make_folder, write_bytes, write_text)",
	"input": "input's actions with remappable keys and default controller buttons, tick values, routes, the Controls label, rumble, lights, sticks; the input_frame, action_pressed, action_released and race_input hooks",
	"game_files": "plugin.cfg's data / data_below folders and game_files' add_file, add_chunk, read_bytes and load_res: whole files or single chunks above or below the original's",
	"plugin_cars": "cars from GameFiles in the car menus (CAR<id>.RES with its ST and STDA / STDB files) while the plugin is on",
	"car_list": "game_files.cars: every car there with its id, names and the plugin that added it",
	"car_paint": "game_files.copy_car, recolor_car and add_colors: a car copied under a new id, its paint and parts recolored, new colors for the cars' drawing",
	"options": "plugin.cfg's [options] and settings.add: bool, choice and int settings on the plugin's settings screen (keys are actions', bound on the Controls pages)",
	"display_options": "Menus.display_options: buttons after the in-race Display Options' own, run over the race",
	"extras_menu": "Menus.extras: entries of the Extras menu, an Options button shown when any is there",
	"controllers": "Game.controllers (Controllers): the game controllers' devices, rumble, sticks (stick) and the Controls pages' capture; null in a scripted launch",
	"controls_menu": "Menus.controls: entries of the Controls page, or of a player's page (\"player\"); ControlsMenu.edit for a binding source (BindingSource)",
	"main_menu": "Menus.main_picture and Menus.main_areas: the main menu's picture and hit areas",
	"track_pieces": "host.track (TrackRegistry): track pieces with an original stand-in in the .TRK and a .TRX sidecar; their physics, path, model and editor icon",
	"sim": "host.sim (SimRegistry): the sim_* hooks, car_data, track_point and sim_event; routines replaced or wrapped, entity and attachment kinds, plugin state kept by the state copies, recorded plugin actions",
	"race_options": "options that change the race (PluginInfo.affects_race) recorded in a replay's sidecar and played back with it, and a piece plugin's in a track's .TRX for its races, without changing the settings",
	"opponent_driver": "StuntsPlugin.drive_opponent: the opponent's car driven by the plugin's input on the player's rules (CarSim.human), an entry of its own on the opponent menu; InputRouter.route_source for a controller of its own",
	"car_menu_frame": "the car_menu_frame hook: the car menu's car, camera and world for plugin nodes, an overlay behind the car, and the shading stage on that car",
	"drawing_shading": "ViewRegistry.set_shading: GLSL spliced into the race's drawings for their colour and for depth cameras, compiled per view (STAGE_SEAT), render layers per kind of drawing, the sky canvas's ground, and the frame's moving drawings, track changes, track drawings, the animated paint and the palette",
	"race_container": "StuntsPlugin.set_race_container: the race's view put in the window in a Control of the plugin's, with seat views of the same race from the opponent's car (TrackView.add_seat_view)",
	"respawn": "Race.respawn: a car put back at rest at a CarSim.respawn_point it gave earlier, its crash and the race end it began undone; CarSim.respawns holds the race's end while a crashed car waits for it",
	"sim_queries": "CarSim.set_grip, set_power and set_brakes (per-car grip, engine and brake scales kept by the state copies), SimPlugins.surface_at, on_road and body_height, entity owners and ignore_owner, a kind's update callable and the frame's entities",
}
## Underscore methods of a plugin that are not hooks.
const NOT_HOOKS := ["_plugin_loaded", "_plugin_unloading", "_init", "_notification", "_to_string", "_get", "_set", "_get_property_list", "_validate_property", "_property_can_revert", "_property_get_revert"]
const DATA_ROOT := "user://plugin_data"
const DEFAULT_DIR := "res://plugins"
## A .pck's first four bytes ("GDPC").
const PCK_MAGIC := 0x43504447
const _NONE := []
## Hooks run each frame or tick, and the sim ones, skip the menu snapshot
## (_menus_before): it would cost the frame.
const _UNRECORDED := ["race_frame", "seat_frame", "camera_offset", "input_frame", "race_input", "sim_event"]
## Id of the plugin whose code the host runs now, "" for none: the owner a
## registry records when none is given (owner_or).
static var acting := ""
## res:// paths the engine mounted as files for folder entries; never opened.
static var phantoms := {}

var game: Game
var settings: GameSettings
## Sim routines, entity and attachment kinds, plugin race state.
var sim := SimRegistry.new(self)
## Plugin track pieces: stand-ins in the .TRK, the pieces in a .TRX beside it.
var track := TrackRegistry.new(self)
## Every plugin found, in the order found.
var found: Array[PluginInfo] = []
## The plugins running, in load order; one that fails leaves it.
var loaded: Array[PluginInfo] = []
## A race_input filter changed an input byte: the launch counts as a sim one.
var input_changed := false
## Hook -> sorted [[order, sequence, Callable, owner, warned], ...]; replaced,
## never changed in place, so a running hook keeps the list it began with.
var _hooks := {}
## Service id -> [object, owner id].
var _services := {}
## Parent of the plugins' data folders; temporary (use_temp_data); "" none.
var data_root := DATA_ROOT
## use_temp_data: data_root is a temporary folder, made when first asked for.
var _use_temp := false
## The temporary folder of use_temp_data; removed with it by shutdown.
var _temp_dir: DirAccess
var _sequence := 0
## res://plugins/ folder -> where it came from (the game's pack or an archive).
var _folder_source := {}
## "<id>/<key>" of each setting whose setting_changed runs now (set_setting).
var _notifying := {}
## Race option values standing in for the settings', and who set them.
var _race_options := {}
var _race_options_by := 0
## The menus, from menus_ready on; plugins switched on live get them.
var menus: Menus
## What each plugin changed in the menus' tables (MenuChanges).
var menu_changes := MenuChanges.new()
## discover's folders and every archive it saw, for discover_new.
var _dirs := PackedStringArray()
var _archives := {}


func _init(owner: Game, game_settings: GameSettings) -> void:
	game = owner
	settings = game_settings


## The folders searched besides the game's own pack.
static func search_dirs() -> PackedStringArray:
	return PackedStringArray([OS.get_executable_path().get_base_dir().path_join("plugins"), "user://plugins"])


## Finds the game's own plugins, then those in `dirs` (folders, then archives).
func discover(dirs: PackedStringArray) -> void:
	_dirs = dirs
	for folder in _folders(DEFAULT_DIR):
		_folder_source[folder] = "the game's own files"
		if FileAccess.file_exists(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg")):
			_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), DEFAULT_DIR.path_join(folder), true)
	for base in dirs:
		_scan(base, false)


## `base`'s plugin folders, then its archives, added and mounted; only_new
## leaves out those already found.
func _scan(base: String, only_new: bool) -> void:
	for folder in _folders(base):
		var dir := base.path_join(folder)
		if not FileAccess.file_exists(dir.path_join("plugin.cfg")):
			continue
		if only_new and found.any(func(i: PluginInfo) -> bool: return i.dir == dir):
			continue
		_add(dir.path_join("plugin.cfg"), dir, false)
	if not DirAccess.dir_exists_absolute(base):
		return
	var archives := Array(DirAccess.get_files_at(base)).filter(func(f: String) -> bool: return f.get_extension().to_lower() in ["pck", "zip"] and not (only_new and _archives.has(base.path_join(f))))
	archives.sort()
	for file in archives:
		_archives[base.path_join(file)] = true
		_mount(base.path_join(file))


## Finds plugins put in discover's folders since; returns the new ones.
func discover_new() -> Array[PluginInfo]:
	var before := found.size()
	for base in _dirs:
		_scan(base, true)
	var out: Array[PluginInfo] = []
	for i in range(before, found.size()):
		var info := found[i]
		info.was_on = _enabled_now(info)
		if not info.problem.is_empty():
			_skip(info, info.problem)
		out.append(info)
	return out


## Whether `info` loads now: no problem, and its setting is on.
func _enabled_now(info: PluginInfo) -> bool:
	return info.problem.is_empty() and settings.plugin_enabled(info.id, info.default_on)


## takes_over (PluginInfo): an older plugin's settings become `info`'s, once.
func _take_over(info: PluginInfo) -> void:
	if settings == null or not info.problem.is_empty():
		return
	for old: Variant in info.takes_over:
		var keys: Variant = info.takes_over[old]
		if not keys is Dictionary:
			continue
		for key: Variant in keys:
			var section := "plugin.%s" % old
			if not settings.has_value(section, str(key)):
				continue
			var to := str(keys[key])
			var value: Variant = settings.plugin_option(str(old), str(key))
			if to == "on":
				if value is bool and value and not settings.has_plugin_switch(info.id):
					settings.set_plugin_enabled(info.id, true)
			elif not settings.has_value("plugin.%s" % info.id, to):
				settings.set_plugin_option(info.id, to, value)
			settings.forget(section, str(key))


## Loads the plugins that are on, in order.
func load_enabled() -> void:
	var pool := {}
	for info in found:
		_take_over(info)
	for info in found:
		info.was_on = _enabled_now(info)
		if not info.problem.is_empty():
			if info.id.is_empty() or settings.plugin_enabled(info.id, info.default_on):
				_skip(info, info.problem)
			else:
				info.skipped = info.problem
		elif info.was_on:
			pool[info.id] = info
	# drop those whose depends are not loading, until none drops
	var changed := true
	while changed:
		changed = false
		for id in pool.keys():
			var info: PluginInfo = pool[id]
			for dep in info.depends:
				if not pool.has(dep):
					_skip(info, "needs plugin %s, %s" % [dep, "which is not loading" if _find(dep) != null else "which is not there"], true)
					pool.erase(id)
					changed = true
					break
	for info in _ordered(pool):
		_instantiate(info)
	if not loaded.is_empty():
		var titles := PackedStringArray()
		for info in loaded:
			titles.append(info.title())
		print("Plugins: ", ", ".join(titles))


## Not vanilla (no high scores): a sim plugin loaded or failed, a sim_reason
## (game files, hooks), or a race_input filter changed the input.
func any_sim_plugin_on() -> bool:
	if input_changed:
		return true
	for info in found:
		if info.plugin != null and ("sim" in info.layers or not info.sim_reason.is_empty()):
			return true
	return false


## The sim and track plugins (failed ones last): id -> replay_version, what a
## replay made now records (ReplayFile's sidecar).
func sim_plugin_versions() -> Dictionary:
	var out := {}
	for info in loaded:
		if _counts_for_replay(info):
			out[info.id] = replay_version(info)
	for info in found:
		if info.plugin != null and not out.has(info.id) and _counts_for_replay(info):
			out[info.id] = replay_version(info)
	return out


## What a replay records for `info`: its version, with " failed" once it failed.
static func replay_version(info: PluginInfo) -> String:
	return info.version + (" failed" if not info.failed.is_empty() else "")


## Race option values of sim_plugin_versions' plugins: what a replay records.
func race_option_values() -> Dictionary:
	return option_values_of(sim_plugin_versions())


## Race option values of the running plugins in `ids`: id -> {key: value}, as
## settings.value gives them now (fitted; the race's while one runs).
func option_values_of(ids: Dictionary) -> Dictionary:
	var out := {}
	for id: String in ids:
		var info := _find(id)
		if info == null or info.plugin == null:
			continue
		var values := {}
		for spec in info.race_options():
			values[spec["key"]] = option_value(info, spec["key"])
		if not values.is_empty():
			out[id] = values
	return out


## `values` stand in for the settings' (settings.value) until end_race_options with
## the same `by` (the race's view); {} for none.
func use_race_options(values: Dictionary, by: Object) -> void:
	_race_options = values.duplicate(true)
	_race_options_by = by.get_instance_id() if by != null else 0


func end_race_options(by: Object) -> void:
	if by != null and by.get_instance_id() == _race_options_by:
		_race_options = {}
		_race_options_by = 0


## Plugin `info`'s option `key`: the race's value during a race, else the
## saved one, else `default`, else the declared default; fitted to its spec.
func option_value(info: PluginInfo, key: String, default: Variant = null) -> Variant:
	var spec := info.option_spec(key)
	if default == null:
		default = spec.get("default")
	var recorded := race_option(info.id, key)
	if not recorded.is_empty():
		return recorded[0]
	var v: Variant = settings.plugin_option(info.id, key, default) if settings != null else default
	return PluginInfo.fit_value(spec, v) if not spec.is_empty() else v


## The race's value for plugin `id`'s option `key`: [value], [] when none.
func race_option(id: String, key: String) -> Array:
	if _race_options.is_empty() or not _race_options.has(id) or not (_race_options[id] as Dictionary).has(key):
		return _NONE
	return [_race_options[id][key]]


## Why a replay's race option `values` (id -> {key: value}) of plugins `named`
## (id -> version) cannot play with the plugins running; empty when they can.
func race_option_problem(values: Dictionary, named: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	for id: String in values:
		if not named.has(id):
			lines.append("%s: options, not in it" % id)
			continue
		var info := _find(id)
		if info == null or info.plugin == null:
			continue  # plugin_problem names the plugin itself
		if not changes_races(info):
			# it changes no race now (a setting turned off since): name each recorded
			# value the settings lack
			var before := lines.size()
			for key: String in values[id]:
				if str(option_value(info, key)) != str(values[id][key]):
					var v: Variant = values[id][key]
					lines.append("Set %s to %s" % [str(info.option_spec(key).get("label", key)), ("On" if v else "Off") if v is bool else str(v)])
			if lines.size() == before:
				lines.append("Set %s's settings as recorded" % info.name)
			continue
		for key: String in values[id]:
			var spec := info.option_spec(key)
			if spec.is_empty() or not info.affects_race(spec):
				lines.append("%s: no race option %s" % [id, key])
			elif not PluginInfo.takes_value(spec, values[id][key]):
				lines.append("%s: %s %s not taken" % [id, key, str(values[id][key])])
	for id: String in named:
		var info := _find(id)
		if info == null or info.plugin == null:
			continue
		for spec in info.race_options():
			if not values.has(id) or not (values[id] as Dictionary).has(spec["key"]):
				lines.append("%s: no %s in it" % [id, spec["key"]])
	return lines


static func _counts_for_replay(info: PluginInfo) -> bool:
	return "sim" in info.layers or "track" in info.layers or not info.sim_reason.is_empty()


## Plugin `id` is running (loaded, not failed) at `version` ("" any).
func running(id: String, version := "") -> bool:
	var info := _find(id)
	return info != null and info.plugin != null and info.failed.is_empty() and (version.is_empty() or info.version == version)


## Plugin `id`'s manifest, null when none was found.
func info_of(id: String) -> PluginInfo:
	return _find(id)


## Plugin `owner` is a sim plugin; `why` is its sim_reason unless it has one.
## from_layer: `why` names a routine layer joined (unmark_sim undoes it).
func mark_sim(owner: String, why: String, from_layer := false) -> void:
	var info := _find(owner)
	if info != null and info.sim_reason.is_empty():
		info.sim_reason = why
		info.sim_reason_is_layer = from_layer


## Plugin `owner` is no longer a sim plugin when its sim_reason is a routine
## layer's and nothing of it is left in the sim registry or a sim hook.
func unmark_sim(owner: String) -> void:
	var info := _find(owner)
	if info == null or not info.sim_reason_is_layer:
		return
	if sim.owns(owner):
		return
	for hook: String in HOOKS:
		if HOOKS[hook].get("sim", false) and _hooks.get(hook, _NONE).any(func(e: Array) -> bool: return e[3] == owner):
			return
	info.sim_reason = ""
	info.sim_reason_is_layer = false
	GameFiles.recheck_sim(info)


## Hook `hook_name`'s callables in order, each [Callable, owner id].
func hook_entries(hook_name: String) -> Array:
	var out := []
	for entry: Array in _hooks.get(hook_name, _NONE):
		out.append([entry[2], entry[3]])
	return out


## Warns for each key of `spec` not in `keys` (name -> Variant types) or of a
## type not listed; used as is, a wrong one reads as its default.
static func warn_spec(spec: Dictionary, keys: Dictionary, what: String, owner: String) -> void:
	var prefix := tag(owner)
	for k: Variant in spec:
		if not keys.has(k):
			push_warning("%s%s: no key %s (it has %s); left unread." % [prefix, what, k, ", ".join(keys.keys())])
		elif not typeof(spec[k]) in keys[k]:
			push_warning("%s%s: %s is a %s, not a %s; its default used." % [prefix, what, k, type_string(typeof(spec[k])), " or ".join((keys[k] as Array).map(func(t: int) -> String: return type_string(t)))])


## `owner`, or the plugin whose code runs now when it is "" (acting).
static func owner_or(owner: String) -> String:
	return owner if owner != "" else acting


## "[owner] " to start a warning with, "" for the core's.
static func tag(owner: String) -> String:
	return "[%s] " % owner if owner != "" else ""


## `fn` called with `args` as plugin `owner`'s code ("" the core's), so what
## it registers is that plugin's.
static func call_as(owner: String, fn: Callable, args := []) -> Variant:
	var was := acting
	acting = owner
	var out: Variant = fn.callv(args)
	acting = was
	return out


## A Callable that runs `fn` as `owner`'s code (call_as), any arguments.
static func owned(owner: String, fn: Callable) -> Callable:
	return func(...args: Array) -> Variant: return call_as(owner, fn, args)


## Plugin `id`'s setting `key` saved; its setting_changed runs when the value
## is another, unless it runs for that key already.
func set_setting(id: String, key: String, value: Variant) -> void:
	var info := _find(id)
	var default: Variant = info.option_spec(key).get("default") if info != null else null
	var before: Variant = settings.plugin_option(id, key, default)
	settings.set_plugin_option(id, key, value)
	var running_now := id + "/" + key
	if (typeof(before) == typeof(value) and before == value) or _notifying.has(running_now):
		return
	_notifying[running_now] = true
	_call_hook_of(id, "setting_changed", [key, value])
	_notifying.erase(running_now)


## `info` counts for replays and races (sim or track layers, a sim_reason,
## track pieces), so it switches only outside a race.
static func changes_races(info: PluginInfo) -> bool:
	return _counts_for_replay(info) or info.has_pieces


## Why `info` cannot switch now, "" when it can: it changes races and one is on.
func switch_problem(info: PluginInfo) -> String:
	if game != null and game.in_race() and changes_races(info):
		return "switches only outside a race"
	return ""


## Switches `info` on or off now and in settings.cfg, unless switch_problem
## objects. Steps: docs/plugins/lifecycle.md.
func switch(info: PluginInfo, on: bool) -> void:
	if not switch_problem(info).is_empty() or info.id.is_empty():
		return
	settings.set_plugin_enabled(info.id, on)
	info.was_on = on
	if on:
		if info.plugin == null:
			info.refresh()
			info.skipped = ""
			info.waiting_on_dependency = false
			info.failed = ""
			if not info.problem.is_empty():
				_skip(info, info.problem)
			else:
				var wanted: Array[PluginInfo] = [info]
				await load_waiting(wanted)
	else:
		for other in _dependents(info):
			_unload(other)
			# still on: back with it (load_waiting), as the next launch skips it without it
			other.skipped = "needs plugin %s, which is not loading" % info.id
			other.waiting_on_dependency = true
		_unload(info)
		if game != null:
			game.plugins_changed()


## Loads `wanted` and plugins waiting on a dependency until no more can; then
## each new one's menus_ready.
func load_waiting(wanted: Array[PluginInfo]) -> void:
	var made: Array[PluginInfo] = []
	var changed := true
	while changed:
		changed = false
		var pool := {}
		for info in found:
			if info.plugin == null and info.problem.is_empty() and settings.plugin_enabled(info.id, info.default_on) and (info in wanted or info.waiting_on_dependency):
				pool[info.id] = info
		for id in pool.keys():
			var info: PluginInfo = pool[id]
			for dep in info.depends:
				var d := _find(dep)
				if (d == null or d.plugin == null or not d.failed.is_empty()) and not pool.has(dep):
					info.skipped = "needs plugin %s, %s" % [dep, "which is not loading" if d != null else "which is not there"]
					info.waiting_on_dependency = true
					pool.erase(id)
					break
		for info in _ordered(pool):
			info.skipped = ""
			info.waiting_on_dependency = false
			wanted.erase(info)
			_instantiate(info)
			if info.plugin != null:
				made.append(info)
				changed = true
	if menus != null:
		for info in made:
			for entry: Array in _hooks.get("menus_ready", _NONE).duplicate():
				if entry[3] == info.id:
					await _run_owned(entry, [menus])
	if not made.is_empty() and game != null:
		game.plugins_changed()
		var card := settings.sound_backend()
		var song_again := false
		for info in made:
			if not card in GameSettings.CARDS and game.sound_card != card and str(game.sounds.find(card).get("owner", "")) == info.id and game.sounds.available(card):
				game.switch_card(card, int(menus.config["music"]) if menus != null else 1, int(menus.config["sound_effects"]) if menus != null else 1)
				song_again = true
			if _changes_song(info):
				song_again = true
		if song_again and menus != null and menus.song.size() == 3:
			game.sounds.play_song(menus.song)


## The loaded plugins that depend on `info`, even indirectly; last loaded first.
func _dependents(info: PluginInfo) -> Array[PluginInfo]:
	var off := {info.id: true}
	var out: Array[PluginInfo] = []
	var grew := true
	while grew:
		grew = false
		for other in found:
			if other.plugin != null and not off.has(other.id) and Array(other.depends).any(func(d: String) -> bool: return off.has(d)):
				off[other.id] = true
				out.append(other)
				grew = true
	out.sort_custom(func(a: PluginInfo, b: PluginInfo) -> bool: return _load_index(a) > _load_index(b))
	return out


## `info`'s place in load order; failed ones (out of `loaded`) after, as found.
func _load_index(info: PluginInfo) -> int:
	var at := loaded.find(info)
	return at if at >= 0 else loaded.size() + found.find(info)


## `info` joined the menu_song hook or gives the playing menu song's file, so
## the song plays again when it loads, unloads or fails.
func _changes_song(info: PluginInfo) -> bool:
	if _hooks.get("menu_song", _NONE).any(func(e: Array) -> bool: return e[3] == info.id):
		return true
	return menus != null and menus.song.size() == 3 and GameFiles.gives(info, menus.song[0] + ".KMS")


## Takes `info` out: _plugin_unloading, every entry it owns removed, its menu
## changes undone, its object let go.
func _unload(info: PluginInfo) -> void:
	var plugin := info.plugin
	if plugin == null:
		return
	call_as(info.id, plugin._plugin_unloading)
	var song_changed := _changes_song(info)
	_drop_entries(info)
	if not joined("race_input"):
		input_changed = false
	sim.unload_owner(info.id)
	track.remove_owner(info.id)
	GameFiles.remove_plugin(info)
	loaded.erase(info)
	plugin._record.release()
	info.plugin = null
	info.reset_runtime()
	_restore_card_and_song(song_changed)
	print("Plugin %s switched off." % info.id)


## Awaits each menus_ready callable, its menu changes recorded as its plugin's.
func menus_ready(the_menus: Menus) -> void:
	menus = the_menus
	for entry: Array in _hooks.get("menus_ready", _NONE):
		await _run_owned(entry, [menus])


## Awaits a hook entry's callable with `args` as its plugin's code (acting),
## its menu changes recorded.
func _run_owned(entry: Array, args: Array) -> void:
	var fn: Callable = entry[2]
	if not fn.is_valid():
		return
	var before := MenuChanges.snapshot(menus) if menus != null else {}
	var was := acting
	acting = entry[3]
	await fn.callv(args)
	acting = was
	_menus_after(before, entry[3])


## The menus' tables before a callable of `hook_name` runs, for _menus_after;
## {} before the menus, without an owner, and for per-frame and sim hooks.
func _menus_before(hook_name: String, owner: String) -> Dictionary:
	if menus == null or owner.is_empty() or hook_name in _UNRECORDED or HOOKS[hook_name].get("sim", false):
		return {}
	return MenuChanges.snapshot(menus)


## Records what changed in the menus' tables since `before` as `owner`'s.
func _menus_after(before: Dictionary, owner: String) -> void:
	if menus != null and not before.is_empty():
		menu_changes.record(menus, before, owner)
		var info := info_of(owner)
		if info != null and not info.failed.is_empty():
			menu_changes.undo(menus, owner)  # it failed inside this hook


func is_enabled(id: String) -> bool:
	for info in found:
		if info.id == id:
			return settings.plugin_enabled(id, info.default_on)
	return settings.plugin_enabled(id)


## The game has hook `hook_name` (HOOKS).
func has_hook(hook_name: String) -> bool:
	return HOOKS.has(hook_name)


## Hook `hook_name`'s kind (AWAIT, CALL or FILTER), "" when there is none.
func hook_kind(hook_name: String) -> String:
	return str(HOOKS[hook_name]["kind"]) if HOOKS.has(hook_name) else ""


## Why plugin code may not join or leave hook `hook_name` now; "" when it may.
func hook_problem(hook_name: String) -> String:
	if not HOOKS.has(hook_name):
		var near := _nearest_hook(hook_name)
		return "no hook named \"%s\"%s" % [hook_name, " (did you mean %s?)" % near if near != "" else ""]
	if is_race_hook(hook_name) and game != null and game.in_race():
		return "%s does not change during a race" % hook_name
	return ""


## Race code's hooks and sim_event, which change only outside a race.
static func is_race_hook(hook_name: String) -> bool:
	return hook_name == "sim_event" or HOOKS.get(hook_name, {}).get("sim", false)


## `fn` has joined hook `hook_name`.
func has_joined(hook_name: String, fn: Callable) -> bool:
	return _hooks.get(hook_name, _NONE).any(func(e: Array) -> bool: return e[2] == fn)


## The game has feature `feature` (FEATURES).
func has_feature(feature: String) -> bool:
	return FEATURES.has(feature)


## Joins `hook_name` with `fn` at `order` (lower first, ties in join order) for
## `owner` ("": fn's plugin, else acting); false for an unknown hook.
func add_hook(hook_name: String, fn: Callable, order := 0, owner := "") -> bool:
	if owner.is_empty() and fn.get_object() is StuntsPlugin:
		owner = (fn.get_object() as StuntsPlugin).own_id()
	owner = owner_or(owner)
	if not HOOKS.has(hook_name):
		push_warning("%s%s; not joined." % [tag(owner), hook_problem(hook_name)])
		return false
	var entries: Array = _hooks.get(hook_name, []).duplicate()
	entries.append([order, _sequence, fn, owner, false])
	_sequence += 1
	entries.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	_hooks[hook_name] = entries
	if HOOKS[hook_name].get("sim", false) and owner != "":
		mark_sim(owner, "joins the %s hook" % hook_name)
	return true


## Takes `fn` out of hook `hook_name`.
func remove_hook(hook_name: String, fn: Callable) -> void:
	if _hooks.has(hook_name):
		_hooks[hook_name] = _hooks[hook_name].filter(func(e: Array) -> bool: return e[2] != fn)


## Hook `hook_name` has callables (the core skips making its arguments if not).
func joined(hook_name: String) -> bool:
	return not _hooks.get(hook_name, _NONE).is_empty()


## Runs AWAIT hook `hook_name`'s callables with `args`, each awaited.
func run_hook(hook_name: String, args := []) -> void:
	assert(hook_kind(hook_name) == AWAIT, "run_hook of %s, not an AWAIT hook" % hook_name)
	for entry: Array in _hooks.get(hook_name, _NONE):
		var fn: Callable = entry[2]
		if fn.is_valid():
			var before := _menus_before(hook_name, entry[3])
			var was := acting
			acting = entry[3]
			await fn.callv(args)
			acting = was
			_menus_after(before, entry[3])


## Runs CALL hook `hook_name`'s callables with `args`, none awaited.
func call_hook(hook_name: String, args := []) -> void:
	assert(hook_kind(hook_name) == CALL, "call_hook of %s, not a CALL hook" % hook_name)
	for entry: Array in _hooks.get(hook_name, _NONE):
		var fn: Callable = entry[2]
		if fn.is_valid():
			var before := _menus_before(hook_name, entry[3])
			call_as(entry[3], fn, args)
			_menus_after(before, entry[3])


## Runs input_frame, each callable with a feed of its own plugin's that works
## only during the call.
func input_frame(delta: float) -> void:
	for entry: Array in _hooks.get("input_frame", _NONE):
		var fn: Callable = entry[2]
		var info := _find(entry[3])
		if not fn.is_valid() or info == null or info.plugin == null:
			continue
		var feed := StuntsPlugin.InputFeedApi.new(info.plugin._record)
		var before := _menus_before("input_frame", entry[3])
		call_as(entry[3], fn, [feed, delta])
		_menus_after(before, entry[3])
		feed.close()


## Runs CALL hook `hook_name`'s callables that plugin `owner` joined.
func _call_hook_of(owner: String, hook_name: String, args := []) -> void:
	assert(hook_kind(hook_name) == CALL, "_call_hook_of %s, not a CALL hook" % hook_name)
	for entry: Array in _hooks.get(hook_name, _NONE):
		var fn: Callable = entry[2]
		if entry[3] == owner and fn.is_valid():
			var before := _menus_before(hook_name, owner)
			call_as(owner, fn, args)
			_menus_after(before, owner)


## `value` through each callable, the last's result. A bool turned false ends
## it (a veto); a wrong type is passed over, a number keeps its type.
func filter_hook(hook_name: String, value: Variant, args := []) -> Variant:
	return _filter(hook_name, value, args, "")[0]


## filter_hook's value, and the plugin whose filter last changed the value's
## `key`, "" for none.
func filter_hook_owner(hook_name: String, value: Dictionary, key: String) -> Array:
	return _filter(hook_name, value, [], key)


func _filter(hook_name: String, value: Variant, args: Array, key: String) -> Array:
	assert(hook_kind(hook_name) == FILTER, "filter_hook of %s, not a FILTER hook" % hook_name)
	var changed_by := ""
	for entry: Array in _hooks.get(hook_name, _NONE):
		var fn: Callable = entry[2]
		if not fn.is_valid():
			continue
		var before: Variant = value
		var had: Variant = (value as Dictionary).get(key) if key != "" else null
		var tables := _menus_before(hook_name, entry[3])
		var out: Variant = call_as(entry[3], fn, [value] + args)
		_menus_after(tables, entry[3])
		var t := typeof(value)
		var u := typeof(out)
		if u == t:
			value = out
		elif (t == TYPE_INT or t == TYPE_FLOAT) and (u == TYPE_INT or u == TYPE_FLOAT):
			value = int(out) if t == TYPE_INT else float(out)
		elif not entry[4]:
			entry[4] = true
			push_warning("%sfilter hook %s: returned %s for a %s; passed over." % [tag(entry[3]), hook_name, type_string(u), type_string(t)])
		if key != "" and not is_same((value as Dictionary).get(key), had):
			changed_by = entry[3]
		if t == TYPE_BOOL and before and not value:
			return [false, changed_by]
	return [value, changed_by]


## Publishes `object` as service `id` for `owner` ("": acting); the first to
## provide an id keeps it (false and a warning for the others).
func provide(id: String, object: Object, owner := "") -> bool:
	owner = owner_or(owner)
	if _services.has(id):
		push_warning("%sservice %s is already provided by %s; not replaced." % [tag(owner), id, _services[id][1]])
		return false
	_services[id] = [object, owner]
	return true


## Service `id`'s object, null when none provides it.
func service(id: String) -> Object:
	var entry: Array = _services.get(id, _NONE)
	return entry[0] if not entry.is_empty() else null


## Plugin data folders go in a temporary folder (a scripted launch), made when
## first asked for and removed by shutdown.
func use_temp_data() -> void:
	_use_temp = true
	data_root = ""


## Plugin `id`'s folder data_root/<id>, made if missing when `make`; "" if
## none, or when it is missing and not to be made.
func data_dir(id: String, make: bool) -> String:
	if make and _use_temp and _temp_dir == null and not id.is_empty():
		_use_temp = false
		_temp_dir = DirAccess.create_temp("stunts_plugin_data")
		data_root = _temp_dir.get_current_dir() if _temp_dir != null else ""
	if data_root.is_empty() or id.is_empty():
		return ""
	var dir := data_root.path_join(id)
	if not DirAccess.dir_exists_absolute(dir):
		if not make:
			return ""
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK:
			push_warning("[%s] its data folder %s could not be made (error %d)." % [id, dir, err])
			return ""
	return dir


## Takes out `info` (`why` on the Plugins page) and its registry entries; what
## stays is in docs/plugins/lifecycle.md.
func fail(info: PluginInfo, why: String) -> void:
	if not info.failed.is_empty():
		return
	info.failed = why if why != "" else "failed"
	push_warning("[%s] failed: %s." % [info.id, info.failed])
	var song_changed := _changes_song(info)
	_drop_entries(info)
	sim.remove_owner(info.id)
	GameFiles.remove_plugin(info)
	loaded.erase(info)
	if info.plugin != null:
		info.plugin._record.release()
	_restore_card_and_song(song_changed)


## Hooks, services, menu changes and the views, sounds, input, controllers and
## car paint entries that `info` owns, removed.
func _drop_entries(info: PluginInfo) -> void:
	for hook_name in _hooks.keys():
		_hooks[hook_name] = _hooks[hook_name].filter(func(e: Array) -> bool: return e[3] != info.id)
	for id in _services.keys():
		if _services[id][1] == info.id:
			_services.erase(id)
	if menus != null:
		menu_changes.undo(menus, info.id)
	if game != null:
		game.views.remove_owner(info.id)
		game.sounds.remove_owner(info.id)
		if game.input != null:
			game.input.remove_owner(info.id)
		if game.controllers != null:
			game.controllers.remove_owner(info.id)
	CarPaint.remove_owner(info.id)


## When the sound card was the removed plugin's, the game's own, as the next
## launch picks it; then the menu song again if the card or song changed.
func _restore_card_and_song(song_changed: bool) -> void:
	if game != null and game.sound != null and game.sounds.find(game.sound_card).is_empty():
		game.switch_card(settings.sound_card(), int(menus.config["music"]) if menus != null else 1, int(menus.config["sound_effects"]) if menus != null else 1)
		song_changed = true
	if song_changed and game != null and menus != null and menus.song.size() == 3:
		game.sounds.play_song(menus.song)


## At quit (after game_quit): hooks and services gone, each plugin object let go
## (it and the host hold each other), the temporary data folder removed.
func shutdown() -> void:
	_hooks = {}
	sim.clear()
	track.clear()
	_services = {}
	menu_changes.clear()
	menus = null
	loaded.clear()
	for info in found:
		if info.plugin != null:
			info.plugin._record.release()
			info.plugin = null
	GameFiles.clear_plugins()
	_temp_dir = null  # DirAccess.create_temp's folder goes with its DirAccess
	_use_temp = false
	data_root = ""


func _add(cfg_path: String, from: String, default: bool) -> void:
	var info := PluginInfo.read(cfg_path, from, default)
	if info == null:
		return
	var other := _find(info.id)
	if other != null and info.problem.is_empty():
		info.problem = "the id %s is taken by %s" % [info.id, other.source]
	found.append(info)


## Mounts a .pck / .zip and finds its plugins when all its plugins/<folder>s
## are new; else lists it as broken.
func _mount(file: String) -> void:
	var listing: Variant = archive_files(file)
	if listing == null:
		var why := "the archive could not be read"
		if file.get_extension().to_lower() == "zip" and zip_holds_pack(file):
			why = "the zip holds a Godot pack header (GDPC); repack it"
		found.append(PluginInfo.broken(file, why))
		return
	var why := archive_problem(listing as PackedStringArray)
	if why != "":
		found.append(PluginInfo.broken(file, why))
		return
	# folder -> it has a plugin.cfg
	var folders := {}
	for entry: String in listing as PackedStringArray:
		var parts := entry.trim_prefix("res://").trim_prefix("/").split("/")
		if parts.size() >= 3 and parts[0] == "plugins" and parts[1] != "":
			folders[parts[1]] = folders.get(parts[1], false) or (parts.size() == 3 and parts[2] == "plugin.cfg")
	var with_cfg: Array = folders.keys().filter(func(f: String) -> bool: return folders[f])
	if with_cfg.is_empty():
		found.append(PluginInfo.broken(file, "no plugins/<folder>/plugin.cfg in the archive"))
		return
	for folder in folders:
		var taken := folder_taken(folder, _folder_source)
		if taken != "":
			var owner := taken
			found.append(PluginInfo.broken(file, "its folder plugins/%s/ is already there (from %s); not mounted" % [folder, owner]))
			return
	if not ProjectSettings.load_resource_pack(file, false):
		found.append(PluginInfo.broken(file, "the archive could not be mounted"))
		return
	for folder in folders:
		_folder_source[folder] = file
	for path in archive_phantoms(listing as PackedStringArray):
		phantoms[path] = true
	with_cfg.sort()
	for folder in with_cfg:
		_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), file, false)


## Why an archive may not be mounted, else "": an entry that is no inert extra
## or plugins/<folder>/, a bad path, folder-and-file, or a case-only twin.
static func archive_problem(listing: PackedStringArray) -> String:
	var spelled := {}
	var named := {}
	for entry in listing:
		var bare := entry.trim_prefix("res://").trim_suffix("/")
		named[bare] = named.has(bare)
	for entry in listing:
		if named[entry.trim_prefix("res://").trim_suffix("/")]:
			return "the entry %s is both a folder and a file; not mounted" % entry.left(60)
		if entry.contains("\\"):
			return "an entry has a backslash in its path; not mounted"
		var parts := entry.trim_prefix("res://").split("/")
		for part in parts.slice(0, parts.size() - (1 if entry.ends_with("/") else 0)):
			if part == "" or part == "." or part == "..":
				return "the entry %s has a bad path; not mounted" % entry.left(60)
		if is_inert_extra(entry) and (parts.size() < 3 or parts[0] != "plugins"):
			continue
		if entry == "plugins/":
			continue
		if parts.size() < 3 or parts[0] != "plugins":
			return "the entry %s is not under plugins/<folder>/; not mounted" % entry.left(60)
		var low: String = parts[1].to_lower()
		if spelled.get(low, parts[1]) != parts[1]:
			return "the folders plugins/%s/ and plugins/%s/ differ only in case; not mounted" % [spelled[low].left(40), parts[1].left(40)]
		spelled[low] = parts[1]
	return ""


## Whether an entry is an allowed extra: root README or LICENSE (.txt, .md or
## none), the root __MACOSX/ tree, or a .DS_Store at any depth.
static func is_inert_extra(entry: String) -> bool:
	var parts := entry.trim_prefix("res://").split("/")
	if parts[0] == "__MACOSX":
		return true
	if entry.ends_with("/"):
		return false
	if parts[parts.size() - 1] == ".DS_Store":
		return true
	return parts.size() == 1 and parts[0].to_lower() in ["readme", "readme.txt", "readme.md", "license", "license.txt", "license.md"]


## The res:// paths the engine also registers as files for a listing's folder
## entries (it drops their slash), which no file can be opened at.
static func archive_phantoms(listing: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for entry in listing:
		if entry.ends_with("/"):
			out.append("res://" + entry.trim_prefix("res://").trim_suffix("/"))
	return out


## Whether `path` is a file the engine can open: not a folder, not a folder
## entry's phantom, and not one that climbs out above its start once cleaned.
static func plugin_file_exists(path: String) -> bool:
	if path.is_empty():
		return false
	path = path.simplify_path()
	if phantoms.has(path) or path.trim_prefix("res://").split("/").has(".."):
		return false
	if DirAccess.dir_exists_absolute(path):
		return false
	# an exported script is compiled behind a remap, which ResourceLoader finds
	return FileAccess.file_exists(path) or (path.get_extension() == "gd" and ResourceLoader.exists(path))


## The files in `dir`, less any name that is also a folder or a folder entry's
## phantom file, which the engine lists but cannot open.
static func files_at(dir: String) -> PackedStringArray:
	var folders := DirAccess.get_directories_at(dir)
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if not folders.has(f) and not phantoms.has(dir.path_join(f)):
			out.append(f)
	return out


## Where `folder` already is, among `sources` (folder -> where from), compared
## without regard to case; "" when nowhere.
static func folder_taken(folder: String, sources: Dictionary) -> String:
	var low := folder.to_lower()
	for other: String in sources:
		if other.to_lower() == low:
			return sources[other]
	return ""


## A .zip's entries as Godot mounts it, read strictly: null unless the end
## record, each central entry and its local header agree. Tail bytes are fine.
static func zip_files(file: String) -> Variant:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return null
	var size := f.get_length()
	var first := f.get_32() if size >= 22 else 0
	if first != 0x04034b50 and first != 0x06054b50:
		return null
	f.seek(size - 4)
	if f.get_32() == PCK_MAGIC:
		return null  # Godot would mount the end of it as a .pck
	var span := mini(size, 65557)
	f.seek(size - span)
	var tail := f.get_buffer(span)
	var end := -1
	for i in range(span - 3):
		var sig := tail.decode_u32(i)
		if sig == 0x06054b50:
			end = i
		elif sig == 0x07064b50 or sig == 0x06064b50:
			return null  # the zip64 records Godot would follow
	if end < 0 or end + 22 > span or end + 22 + tail.decode_u16(end + 20) > span:
		return null
	var count := tail.decode_u16(end + 10)
	var cd_size := tail.decode_u32(end + 12)
	var cd_start := tail.decode_u32(end + 16)
	if tail.decode_u16(end + 4) != 0 or tail.decode_u16(end + 6) != 0 or tail.decode_u16(end + 8) != count \
			or count == 0xFFFF or cd_size == 0xFFFFFFFF or cd_start == 0xFFFFFFFF \
			or cd_size > 1 << 24 or cd_start + cd_size != size - span + end:
		return null
	f.seek(cd_start)
	var cd := f.get_buffer(cd_size)
	var out := PackedStringArray()
	var seen := {}
	var at := 0
	for i in count:
		if at + 46 > cd_size or cd.decode_u32(at) != 0x02014b50:
			return null
		var flags := cd.decode_u16(at + 8)
		var method := cd.decode_u16(at + 10)
		var packed := cd.decode_u32(at + 20)
		var length := cd.decode_u16(at + 28)
		var step := 46 + length + cd.decode_u16(at + 30) + cd.decode_u16(at + 32)
		var local := cd.decode_u32(at + 42)
		if flags & 1 != 0 or not method in [0, 8] or length < 1 or length > 255 or at + step > cd_size \
				or cd.decode_u16(at + 34) != 0 or packed == 0xFFFFFFFF or cd.decode_u32(at + 24) == 0xFFFFFFFF \
				or local == 0xFFFFFFFF:
			return null
		var raw := cd.slice(at + 46, at + 46 + length)
		if raw.has(0) or not SidecarText.utf8_ok(raw):
			return null
		var name := raw.get_string_from_utf8()
		if seen.has(name):
			return null
		seen[name] = true
		if local + 30 + length > cd_start:
			return null
		f.seek(local)
		var head := f.get_buffer(30 + length)
		if head.size() != 30 + length or head.decode_u32(0) != 0x04034b50 or head.decode_u16(26) != length \
				or head.slice(30) != raw or head.decode_u16(8) != method \
				or (head.decode_u16(6) != flags and head.decode_u16(6) & 8 == 0) \
				or local + 30 + length + head.decode_u16(28) + packed > cd_start:
			return null
		out.append(name)
		at += step
	return out if at == cd_size and not has_pck_magic(f) else null


## Whether "GDPC" is anywhere in `f`: Godot tries a .pck first, at the start, at
## the end and where the executable's own pck section lies, so none may match.
static func has_pck_magic(f: FileAccess) -> bool:
	f.seek(0)
	var left := f.get_length()
	var carry := PackedByteArray()
	while left > 0:
		var chunk := carry + f.get_buffer(mini(left, 1 << 22))
		left -= chunk.size() - carry.size()
		for shift in 4:  # the magic at each alignment, as native int searches
			var words := (chunk.size() - shift) / 4
			if words > 0 and chunk.slice(shift, shift + words * 4).to_int32_array().find(PCK_MAGIC) >= 0:
				return true
		carry = chunk.slice(maxi(0, chunk.size() - 3))
	return false


## Whether `file` starts like a zip and holds "GDPC" somewhere.
static func zip_holds_pack(file: String) -> bool:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or f.get_length() < 22:
		return false
	var first := f.get_32()
	return (first == 0x04034b50 or first == 0x06054b50) and has_pck_magic(f)


## Whether the engine mounts an archive entry at the path it names. A .zip's
## name gets "res://" in front, a .pck's is kept; both are then simplified.
static func mounts_as_named(name: String, zip: bool) -> bool:
	var bare := (name if zip else name.trim_prefix("res://")).trim_suffix("/")
	if bare.is_empty() or bare.begins_with("/") or bare.contains(":"):
		return false
	var mounted := ("res://" + bare).simplify_path().trim_prefix("res://")
	return mounted == bare


## The paths in a .zip or .pck as they mount under res://, null if unreadable
## (a .pck must be pack format 4, made by this engine or older,
## with no flag but the relative file base).
static func archive_files(file: String) -> Variant:
	if file.get_extension().to_lower() == "zip":
		var walked: Variant = zip_files(file)
		if walked == null:
			return null
		var zip := ZIPReader.new()
		if zip.open(file) != OK:
			return null
		var listed := zip.get_files()
		zip.close()
		if listed != walked:
			return null
		for name in walked as PackedStringArray:
			if not mounts_as_named(name, true):
				return null
		return walked
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return null
	var total := f.get_length()  # read once: a later call clears eof
	if total < 32 or f.get_32() != PCK_MAGIC:
		return null
	var version := f.get_32()
	var major := f.get_32()
	var minor := f.get_32()
	f.get_32()  # patch
	var engine := Engine.get_version_info()
	if major > int(engine["major"]) or (major == int(engine["major"]) and minor > int(engine["minor"])):
		return null  # made by a newer engine: loading it logs an error
	var pack_flags := f.get_32()
	var file_base := f.get_64()
	if file_base > 1 << 60:
		return null
	if version != 4:
		return null  # Godot 4.7 writes pack format 4 only
	f.seek(f.get_64())  # the directory
	if pack_flags & ~2 != 0:
		return null  # encrypted, or sparse (files read from disk instead)
	var count := f.get_32()
	var out := PackedStringArray()
	var seen := {}
	for i in count:
		var length := f.get_32()
		if f.eof_reached() or length > 4096 or f.get_position() + length > total:
			return null
		var raw := f.get_buffer(length)
		var used := length
		while used > 0 and raw[used - 1] == 0:
			used -= 1  # the packer pads names with NULs
		raw = raw.slice(0, used)
		if raw.has(0) or not SidecarText.utf8_ok(raw):
			return null
		var name := raw.get_string_from_utf8()
		if seen.has(name.trim_prefix("res://")):
			return null
		seen[name.trim_prefix("res://")] = true
		if not mounts_as_named(name, false):
			return null
		out.append(name)
		var offset := f.get_64()
		var size := f.get_64()
		f.get_buffer(16)  # md5
		var flags := f.get_32()
		var end := file_base + offset + size
		# a flag is encryption, removal of another file or a delta
		if flags != 0 or offset < 0 or size < 0 or offset > 1 << 60 or size > 1 << 60 or end > total:
			return null
	return null if f.eof_reached() else out


## The folders in `dir` (none when it is not there), sorted.
func _folders(dir: String) -> PackedStringArray:
	if not DirAccess.dir_exists_absolute(dir):
		return PackedStringArray()
	var out := DirAccess.get_directories_at(dir)
	out.sort()
	return out


func _find(id: String) -> PluginInfo:
	if id.is_empty():
		return null
	for info in found:
		if info.id == id:
			return info
	return null


## The pool in load order (depends, after, before), else as found; a circle's
## plugins are skipped, the others' order against them dropped.
func _ordered(pool: Dictionary) -> Array[PluginInfo]:
	var preds := {}
	for id in pool:
		preds[id] = {}
	for id in pool:
		var info: PluginInfo = pool[id]
		for dep in info.depends + info.after:
			if pool.has(dep) and dep != id:
				preds[id][dep] = true
		for next in info.before:
			if pool.has(next) and next != id:
				preds[next][id] = true
	var out: Array[PluginInfo] = []
	# placed, or skipped in a circle: no longer waited for
	var done := {}
	var left: Array = found.filter(func(i: PluginInfo) -> bool: return pool.has(i.id) and pool[i.id] == i)
	while not left.is_empty():
		var next: PluginInfo = null
		for info in left:
			if preds[info.id].keys().all(func(d: String) -> bool: return done.has(d)):
				next = info
				break
		if next != null:
			done[next.id] = true
			out.append(next)
			left.erase(next)
			continue
		# every plugin left waits on another left: those that wait on themselves go
		var waiting := {}
		for info in left:
			waiting[info.id] = true
		var circle: Array = left.filter(func(i: PluginInfo) -> bool: return preds[i.id].keys().any(func(d: String) -> bool: return waiting.has(d) and _reaches(preds, waiting, d, i.id)))
		if circle.is_empty():
			circle = left.duplicate()  # not reached: a plugin waits only on plugins left
		for info in circle:
			var members := PackedStringArray()
			for other in circle:
				if other != info and _reaches(preds, waiting, info.id, other.id) and _reaches(preds, waiting, other.id, info.id):
					members.append(other.id)
			_skip(info, "its load order (depends, after, before) goes round in a circle with %s" % ", ".join(members))
		for info in circle:
			done[info.id] = true
			left.erase(info)
		for info in left:
			for d in preds[info.id]:
				if circle.any(func(c: PluginInfo) -> bool: return c.id == d) and not d in info.depends:
					push_warning("Plugin %s (%s): loads without its order after %s, which is skipped (its load order goes round in a circle)." % [info.id, info.source, d])
	return out


## `to` is `from` or comes before it through the waiting plugins' preds.
func _reaches(preds: Dictionary, waiting: Dictionary, from: String, to: String) -> bool:
	var seen := {}
	var stack := [from]
	while not stack.is_empty():
		var id: String = stack.pop_back()
		if id == to:
			return true
		if seen.has(id):
			continue
		seen[id] = true
		for d in preds[id]:
			if waiting.has(d):
				stack.append(d)
	return false


func _instantiate(info: PluginInfo) -> void:
	for dep in info.depends:
		var d := _find(dep)
		if d == null or d.plugin == null or not d.failed.is_empty():
			_skip(info, "needs plugin %s, which did not load" % dep, true)
			return
	# an exported script is compiled behind a remap, which ResourceLoader finds
	if not plugin_file_exists(info.entry_path()):
		_skip(info, "its entry script %s is not there" % info.entry_path())
		return
	var script := load(info.entry_path()) as GDScript
	if script == null or not script.can_instantiate():
		_skip(info, "its entry script %s did not compile (see the error above)" % info.entry_path())
		return
	var object: Variant = script.new()
	if not (object is StuntsPlugin):
		if object is Object and not (object is RefCounted):
			(object as Object).free()
		_skip(info, "its entry script %s does not extend StuntsPlugin" % info.entry_path())
		return
	var plugin: StuntsPlugin = object
	plugin._start(PluginRecord.new(self, info))
	info.plugin = plugin
	loaded.append(info)
	for folder in info.data:
		GameFiles.add_folder(info, info.dir.path_join(folder), true)
	for folder in info.data_below:
		GameFiles.add_folder(info, info.dir.path_join(folder), false)
	var before := MenuChanges.snapshot(menus) if menus != null else {}
	call_as(info.id, plugin._plugin_loaded)
	if menus != null:
		menu_changes.record(menus, before, info.id)
	if not info.failed.is_empty():
		if menus != null:
			menu_changes.undo(menus, info.id)  # it failed in _plugin_loaded
		return
	var methods := script.get_script_method_list()
	for hook in HOOKS:
		if plugin.has_method("_" + hook):
			if not _takes_args(methods, "_" + hook, hook_arity(hook)):
				push_warning("[%s] method _%s does not take the hook's %d argument(s) (%s); not joined." % [info.id, hook, hook_arity(hook), HOOKS[hook]["args"]])
				continue
			var fn := Callable(plugin, "_" + hook)
			# joined already with add_hook (another order): not again
			if not has_joined(hook, fn):
				add_hook(hook, fn, 0, info.id)
	for method in methods:
		var method_name := str(method["name"])
		if method_name.begins_with("_") and not HOOKS.has(method_name.substr(1)) and not method_name in NOT_HOOKS:
			var near := _nearest_hook(method_name.substr(1))
			if near != "":
				push_warning("[%s] method %s matches no hook (did you mean _%s?)." % [info.id, method_name, near])
	_check_layers(info)


## Warns when what `info` registered while loading changes races but its
## layers name neither sim nor track.
static func _check_layers(info: PluginInfo) -> void:
	if "sim" in info.layers or "track" in info.layers:
		return
	var why := info.sim_reason if not info.sim_reason.is_empty() else ("adds track pieces" if info.has_pieces else "")
	if why != "":
		push_warning("[%s] it %s, but its layers name neither sim nor track." % [info.id, why])


## How many arguments `hook_name`'s callables get (HOOKS' args, value first).
static func hook_arity(hook_name: String) -> int:
	var args := str(HOOKS[hook_name]["args"]).strip_edges()
	return 0 if args.is_empty() else args.count(",") + 1


## Method `method_name` of `methods` takes `count` arguments (true if variadic
## or not a script method).
static func _takes_args(methods: Array, method_name: String, count: int) -> bool:
	for m: Dictionary in methods:
		if str(m["name"]) != method_name:
			continue
		var most: int = (m["args"] as Array).size()
		var least: int = most - (m.get("default_args", []) as Array).size()
		return (int(m.get("flags", 0)) & METHOD_FLAG_VARARG) != 0 or (count >= least and count <= most)
	return true


## The hook `hook_name` likely misspells (2 edits at most), else "".
func _nearest_hook(hook_name: String) -> String:
	var best := ""
	var best_d := 3
	for hook: String in HOOKS:
		var d := _distance(hook_name, hook)
		if d < best_d and d < hook.length() / 3.0:
			best = hook
			best_d = d
	return best


## The edit distance of `a` and `b` (Levenshtein).
static func _distance(a: String, b: String) -> int:
	var row := PackedInt32Array()
	for j in b.length() + 1:
		row.append(j)
	for i in a.length():
		var prev := row[0]
		row[0] = i + 1
		for j in b.length():
			var cur := row[j + 1]
			row[j + 1] = mini(mini(row[j + 1] + 1, row[j] + 1), prev + (0 if a[i] == b[j] else 1))
			prev = cur
	return row[b.length()]


## `info` not loaded for `why`; `waiting`: until a dependency loads.
func _skip(info: PluginInfo, why: String, waiting := false) -> void:
	info.skipped = why
	info.waiting_on_dependency = waiting
	push_warning("Plugin %s (%s) not loaded: %s." % [info.name if info.id.is_empty() else info.id, info.source, why])
