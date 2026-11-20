class_name PluginHost
extends RefCounted
## The plugins (not in the original): found, ordered and loaded by Game once the screen and the
## sound are up, before the menus are made. With none found, or none on, nothing here touches the
## game (vanilla). A scripted launch searches nowhere (Game: no plugins unless --plugins-dir=PATH).
##
## Where (discover): res://plugins/<folder>/plugin.cfg in the game's own pack (default plugins: the
## same loader, they can be switched off but not removed), then the folders Game gives: `plugins/`
## beside the executable, then user://plugins/ (search_dirs), or --plugins-dir's. In each: folders
## with a plugin.cfg, and .pck / .zip files, whose plugins sit under plugins/<folder>/ inside
## (res://plugins/<folder>/ once mounted). Godot mounts an archive at res:// itself, so its listing
## is read first (ZIPReader; a .pck's directory, format 2 or 3, unencrypted): an archive with a
## plugins/<folder>/ that is already there (the game's own or an earlier archive's) is not mounted
## at all, nor one that cannot be read or has no plugins/<folder>/plugin.cfg; it is listed as broken.
## Others are mounted with ProjectSettings.load_resource_pack without replacing any file, whether
## their plugins are on or off; only the plugins on run. The first plugin with an id wins; a
## plugin.cfg that cannot be read or has no valid id is broken and takes no id.
## Which run (load_enabled): those on in user://settings.cfg (GameSettings; a plugin found is on
## until switched off on the Plugins page, or off until switched on with default_on false), with a manifest for an API version from API_OLDEST to
## API_VERSION (PluginInfo) and their `depends` on and loaded; ordered so that each loads after its
## `depends` and `after`, and before its `before`, else in the order found. Plugins whose order goes
## round in a circle are skipped; one only ordered after such a plugin loads without that order (a
## warning says so), one that depends on it is skipped. Any other is skipped with a warning that
## says why (PluginInfo.skipped); a broken one always gets its warning.
## Hooks (HOOKS): named, ordered lists of callables the core runs at fixed points, each of one kind:
## AWAIT (run_hook: each awaited in turn; one-off moments such as setting up the menus), CALL
## (call_hook: each called, never awaited; cheap enough for the 20 Hz tick, each frame and the
## notifications) or FILTER (filter_hook: a value passed through each in turn, each returning it
## changed or as it was; in a bool hook, a callable that turns true to false ends the chain, a veto).
## Every hook is declared in HOOKS with its kind and arguments; add_hook with any other name warns and
## joins nothing. A plugin's method "_<hook>" joins at order 0 unless the plugin joined it itself with
## add_hook in _plugin_loaded (one only a letter or two from a hook's name warns: a typo).
## Order: lower `order` first, then load order (the order joined); nothing else, so it is the same
## every launch. A plugin checks what the game has with has_hook and has_feature (FEATURES; also
## plugin.cfg's `requires`, PluginInfo).
## Simulation (sim: SimRegistry): routine layers, entity and attachment kinds, plugin race state; a
## hook marked `sim` in HOOKS, a layer, a kind or a state makes its plugin a sim plugin (mark_sim,
## sim_reason); sim_plugin_versions is what a replay made now records (ReplayFile's sidecar), with
## race_option_values (the values of their options that change the race); the race's values (a
## replay's own while it plays, else the settings' at its start) stand in for the settings until it
## ends (use_race_options; StuntsPlugin.get_option), so Restart and a replay saved from it agree.
## Track pieces (track: TrackRegistry): pieces on an original stand-in, a .TRX beside the .TRK; a race
## on a track with them records their plugins (PieceMap.plugin_versions) and their race options
## (option_values_of) as sim plugins are, the .TRX's values standing in for the settings'.
## Services (provide, service): objects plugins publish by id for each other; the first wins.
## Data (data_dir): user://plugin_data/<id>/, made when first asked for; a scripted launch writes
## nothing there (Game: use_temp_data, a temporary folder made when first asked for and removed by
## shutdown).
## Game files: a plugin's plugin.cfg `data` / `data_below` folders become GameFiles layers right
## before its _plugin_loaded; a layer that changes vanilla race data makes it a sim plugin.
## Failure (fail): a plugin that cannot work (missing assets) is taken out: its hooks, services and
## sim routine layers go, the Plugins page says why (PluginInfo.failed). Its object stays
## (PluginInfo.plugin), so its entity and attachment kinds, state and game files still work, and it
## still counts for any_sim_plugin_on; a replay records it as failed (replay_version).
## Quit (shutdown, Game after game_quit): the hooks, services and plugin objects let go (a plugin
## and the host hold each other) and the temporary data folder removed.
## Live switching (switch, from the Plugins page; saved in settings.cfg at once, so the next launch
## loads the same ones): on, its plugin.cfg is read again (PluginInfo.refresh: the API and the
## features it requires checked), it and any plugin on that waited for it (its `depends`) are made,
## _plugin_loaded run, then their menus_ready for the menus already made. Off, the plugins loaded that
## depend on it go first, the last loaded first; each gets _plugin_unloading (to let go of what the
## host does not hold: a signal, a node of its own, a rumble), then every entry it owns goes from every
## registry: hooks, services, sim routine layers, entity and attachment kinds and state
## (SimRegistry.unload_owner), track pieces (TrackRegistry), view entries, models, cameras and passes
## (ViewRegistry), sound cards, listeners and sounds playing (SoundRegistry; the AdLib or MT-32 back
## when its card was on), input actions and their holds (InputRouter), new car colours (CarPaint),
## game files and so its cars (GameFiles), and what it changed in the menus' tables (MenuChanges, taken
## around its _plugin_loaded, menus_ready and hooks' callables but the per-frame ones: a core entry it
## replaced put back); PluginInfo.reset_runtime, its object let go. Every registry keeps
## each entry's owner: the one given, else the plugin whose code runs now (acting: set while the host
## runs a plugin's _plugin_loaded, _plugin_unloading, a hook's callable or a sound listener; "" in
## a plugin's own signal handlers, timers and menu callables, and still the awaiting plugin's while
## an AWAIT hook's callable awaits, so code that registers there passes its owner, info.id). A plugin that counts for
## replays (sim or track layers, a sim_reason, track pieces) switches only outside a race
## (switch_problem): a race holds its routines. A plugin loaded live comes last in load order and its
## hooks after the others' of the same order. An archive stays mounted when its plugins go off (Godot
## cannot unmount), so switching one on again reuses it; discover_new finds plugins put in the search
## folders since the launch (new archives mounted then).

## The plugin API this game offers; a plugin's manifest names the one it was written for.
const API_VERSION := 1
## The oldest plugin API this game still runs.
const API_OLDEST := 1
## What a plugin says it touches (plugin.cfg's layers): advisory labels, not enforced; recording
## (which plugins a replay needs) and the high-score rule (a race with a "sim" plugin on never enters
## the high score tables) go by them, and the high-score rule also by a race_input filter that
## changed the input (input_changed).
const LAYERS := ["input", "menu", "data", "view", "sound", "sim", "track"]
## The hook kinds (HOOKS).
const AWAIT := "await"
const CALL := "call"
const FILTER := "filter"
## The hooks the core runs: name -> kind, the arguments its callables get (a FILTER's value first,
## which each returns), and when. `race` is a read-only Dictionary: track (its name), track_file (its
## path, "" for one only in memory), car (id), opponent (0 none, else the driver), opponent_car (id,
## "" without an opponent), replay (a replay plays) and demo (the idle demo plays); race_end adds
## end_kind (the player's end: 1 crash, 2 into water, 3 finish, 4 Esc, the time limit or a full
## replay buffer; 0 none), finished (end_kind 3) and ticks (the ticks run); race_resume adds ticks
## (the tick it goes on from). The race ones only
## notify: nothing a plugin does with them changes the race.
const HOOKS := {
	"menus_ready": {"kind": AWAIT, "args": "menus: Menus", "doc": "the menus made, before the title: their registries and config"},
	"game_quit": {"kind": CALL, "args": "", "doc": "the game about to quit (Exit to DOS or the window closed), once: save here"},
	"race_scene": {"kind": CALL, "args": "scene: Dictionary", "doc": "a race's scene built (drive or replay): root (Node3D for its 3D nodes), camera, overlay (Callable(order) -> Control), cars (PluginViews)"},
	"race_frame": {"kind": CALL, "args": "frame: Dictionary", "doc": "each picture of a race drawn: the read-only interpolated cars, the camera, root and overlay (PluginViews.frame); view only"},
	"seat_frame": {"kind": CALL, "args": "frame: Dictionary", "doc": "each picture of a race's seat view (TrackView.add_seat_view, seat 1) drawn: its frame as race_frame's, with that view's camera, overlay and root (PluginViews.frame); view only"},
	"camera_changed": {"kind": CALL, "args": "camera: Dictionary", "doc": "a race's picture with another camera mode, plugin camera, followed car or dashboard than the one before: mode, plugin_camera, followed, dashboard and from_* (PluginViews)"},
	"camera_mode": {"kind": FILTER, "args": "mode: int, seat: int", "doc": "a race view's camera mode about to be set (DriveCamera.set_mode: 0 cockpit, 1 trackside, 2 chase, 3 track camera; seat 0 the race's view, 1 a seat view's): returned as it was or another of the four; view only"},
	"race_pause": {"kind": CALL, "args": "pause: Dictionary", "doc": "the race stands still (the drive left, a full replay buffer asking, a replay stopped) or moves again: paused, tick, replaying (PluginViews)"},
	"replay_jump": {"kind": CALL, "args": "jump: Dictionary", "doc": "a replay's state put at another tick (back, or forward from a later saved copy) by the replay panel or View Replay: from, to (the tick put at), restart (to 0) (PluginViews)"},
	"menu_song": {"kind": FILTER, "args": "song: Dictionary", "doc": "file_load_audiores: {song, voice, part, stream}; other names, or stream an AudioStream played instead (SoundRegistry)"},
	"evaluation": {"kind": FILTER, "args": "shown: Dictionary, race: Dictionary", "doc": "the evaluation screen's statistics: shown {lines ([[y, text], ...] in place of the original's), outcome, driver, table} returned changed or as it was, given race {stats, fps, opponent, race, text} (EvalScreen._evaluation)"},
	"race_start": {"kind": CALL, "args": "race: Dictionary", "doc": "a race from the menus set up, before its first tick"},
	"race_restart": {"kind": CALL, "args": "race: Dictionary", "doc": "the replay menu's Re-Start Driving: the race again from the start line"},
	"race_resume": {"kind": CALL, "args": "race: Dictionary", "doc": "the replay menu's Continue Driving: the drive goes on from the replay's tick (ticks); a race_end follows"},
	"race_end": {"kind": CALL, "args": "race: Dictionary", "doc": "the drive over (a finish, a crash, Esc, the time limit, a full replay buffer's Yes) or the demo ended; once after each race_start, race_restart and race_resume"},
	"replay_start": {"kind": CALL, "args": "race: Dictionary", "doc": "a replay set up: Load Replay, View Replay or the idle demo (demo true)"},
	"input_frame": {"kind": CALL, "args": "input: InputRouter, delta: float", "doc": "each frame before the menus and the race read input: devices hold and press actions here (set_held, press, move_pointer)"},
	"action_pressed": {"kind": CALL, "args": "action: String", "doc": "an action (InputRouter, the core's or a plugin's) came down this frame, by any key or device"},
	"action_released": {"kind": CALL, "args": "action: String", "doc": "an action let go this frame"},
	"race_input": {"kind": FILTER, "args": "input: int, tick: int", "doc": "the player's input byte for one race tick (the .RPL's: 1 accelerate, 2 brake, 4 right, 8 left, 0x10 Space, 0x20 Enter), returned changed or as it was; one that changes it makes the launch count as a sim plugin's (input_changed)"},
	"option_changed": {"kind": CALL, "args": "plugin_id: String, key: String, value: Variant", "doc": "a plugin's option changed on its settings screen (PluginSettings), saved already"},
	# The race's simulation (SimPlugins; feature "sim"): run in the fixed tick, in order then load
	# order, deterministic. `sim` true: joining makes the plugin a sim plugin (sim_reason).
	"sim_reset": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "init_game_state: the race back at its start (a new race, Restart, a replay from tick 0), after every car's reset: attach, spawn, reset own state here"},
	"sim_before_player": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after the frame is counted, before player_op (race.state.plugin_bits: this tick's recorded plugin actions)"},
	"sim_after_opponent": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after opponent_op (after player_op without an opponent)"},
	"sim_after_camera": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after the camera's follow step (sub_2298C)"},
	"sim_tick_end": {"kind": CALL, "sim": true, "args": "race: Race", "doc": "each racing tick after the debris, the entities and the attachments, before audio_carstate"},
	"car_data": {"kind": FILTER, "args": "data: CarData, car_id: String, role: String", "doc": "a race's car values (simd) just loaded, role \"player\" or \"opponent\": returned changed or as they were; one that changes them is a sim plugin"},
	"track_point": {"kind": CALL, "sim": true, "args": "hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i", "doc": "each build_track_object result (surface, plane, walls) for a point, which the callable may change"},
	"sim_event": {"kind": CALL, "args": "event: Dictionary", "doc": "read-only, after each tick: crash, wall, landing, finish, opponent_near, penalty, piece, contact, damage (SimPlugins.EVENTS)"},
}
## What the game offers plugins (plugin.cfg's `requires`, has_feature): name -> what it is. Features
## come and go without a new API version.
const FEATURES := {
	"hooks": "the AWAIT, CALL and FILTER hooks of HOOKS",
	"views": "Game.views (ViewRegistry): sky_view, hud, dashboard, track_scenery, car_view, debris_view replaced or wrapped",
	"renderers": "ViewRegistry's track_mesh and shape_mesh entries, and track models per element and terrain id",
	"lighting": "ViewRegistry's lighting entry: the race's environment, lights and the default drawings' materials",
	"race_frame": "the race_scene, race_frame and seat_frame hooks: plugin nodes in the race's 3D scene and 2D overlays (PluginViews), a seat view's too; each picture's race time, the cars' wheels, rear and front, the dashboard's steering wheel",
	"view_events": "the camera_changed, race_pause and replay_jump notifications (PluginViews) and the camera_mode filter",
	"pictures": "ViewRegistry.set_picture: a 2D shape of the game files drawn from an image a whole number of times its size, in the menus' pictures and the race's horizon",
	"post_process": "ViewRegistry.add_pass: full-screen shader passes over the final picture, in the race, the menus or both, with the original screen's size, scale and place as uniforms",
	"cameras": "ViewRegistry.add_camera: plugin cameras after the original's four on the camera key",
	"sound_backends": "Game.sounds (SoundRegistry).add_backend: sound cards on the Options menu's Sound card button",
	"plugin_sounds": "SoundRegistry: plugin sound event kinds, listeners and emit; streams (stopped, faded out or let out of their loop), the card's effects and notes on its voices mixed over the game's sound",
	"menu_song": "the menu_song hook: menu songs renamed or replaced by a stream",
	"evaluation": "the evaluation hook: the evaluation screen's statistics, outcome, driver and table",
	"lifecycle": "the game_quit, race_start, race_restart, race_resume, race_end and replay_start notifications",
	"services": "provide and service: objects plugins publish for each other",
	"assets": "StuntsPlugin's loaders: images, textures, sounds, text, JSON, glTF scenes and bytes from its folder",
	"plugin_data": "StuntsPlugin.data_dir: a folder of its own, user://plugin_data/<id>/",
	"input": "Game.input (InputRouter): named actions with remappable keys, plugin actions (with default controller buttons the game controllers bind), devices holding and pressing actions and moving the pointer, the input_frame, action_pressed, action_released and race_input hooks, per-tick plugin action bits",
	"game_files": "GameFiles: plugin.cfg's data / data_below folders, add_data, add_file, add_chunk; whole files or single chunks above or below the original's",
	"plugin_cars": "cars from GameFiles in the car menus (CAR<id>.RES with its ST and STDA / STDB files) while the plugin is on",
	"car_list": "StuntsPlugin.cars: every car there with its id, names and the plugin that added it",
	"car_paint": "StuntsPlugin.copy_car and repaint_car, CarPaint: a car copied under a new id, its paint and parts recoloured, new colours for the cars' drawing",
	"options": "plugin.cfg's [options] and declare_option: bool, choice and int settings on the plugin's settings screen (keys are actions', bound on the Controls pages)",
	"display_options": "Menus.display_options: buttons after the in-race Display Options' own, run over the race",
	"extras_menu": "Menus.extras: entries of the Extras menu, an Options button shown when any is there",
	"controllers": "Game.controllers (Controllers): the game controllers' devices, rumble, sticks (stick) and the Controls pages' capture; null in a scripted launch",
	"controls_menu": "Menus.controls: entries of the Controls page, or of a player's page (\"player\"); ControlsMenu.edit for a binding source (BindingSource)",
	"main_menu": "Menus.main_picture and Menus.main_areas: the main menu's picture and hit areas",
	"track_pieces": "host.track (TrackRegistry): track pieces with an original stand-in in the .TRK and a .TRX sidecar; their physics, path, model and editor icon",
	"sim": "host.sim (SimRegistry): the sim_* hooks, car_data, track_point and sim_event; routines replaced or wrapped, entity and attachment kinds, plugin state kept by the state copies, recorded plugin actions",
	"race_options": "options that change the race (PluginInfo.affects_race) recorded in a replay's sidecar and played back with it, and a piece plugin's in a track's .TRX for its races, without changing the settings",
	"opponent_driver": "StuntsPlugin.drive_opponent: the opponent's car driven by the plugin's input on the player's rules (CarSim.human), an entry of its own on the opponent menu; InputRouter.route_source for a controller of its own",
	"race_container": "StuntsPlugin.set_race_container: the race's view put in the window in a Control of the plugin's, with seat views of the same race from the opponent's car (TrackView.add_seat_view)",
	"sim_queries": "CarSim.set_grip (a per-car grip scale kept by the state copies), SimPlugins.surface_at, on_road and body_height, entity owners and ignore_owner, a kind's update callable and the frame's entities",
}
## The methods of a plugin's script that are not hooks though they start with "_".
const NOT_HOOKS := ["_plugin_loaded", "_plugin_unloading", "_init", "_notification", "_to_string", "_get", "_set", "_get_property_list", "_validate_property", "_property_can_revert", "_property_get_revert"]
const DATA_ROOT := "user://plugin_data"
const DEFAULT_DIR := "res://plugins"
## A .pck's first four bytes ("GDPC").
const PCK_MAGIC := 0x43504447
const _NONE := []
## The hooks run each frame or tick, around which what a plugin changes in the menus' tables is not
## recorded (_menus_before): a snapshot each time would cost the frame; the sim hooks (`sim`) too.
const _UNRECORDED := ["race_frame", "seat_frame", "input_frame", "race_input", "sim_event", "track_point"]
## The id of the plugin whose code the host runs now (its _plugin_loaded, _plugin_unloading or a
## hook's callable), "" for none: the owner a registry records when none is given (owner_or).
static var acting := ""

var game: Game
var settings: GameSettings
## The simulation's plugin registry: routines, entity and attachment kinds, plugin state (SimRegistry).
var sim := SimRegistry.new(self)
## The plugins' track pieces (TrackRegistry): stand-ins in the .TRK, a .TRX sidecar beside it.
var track := TrackRegistry.new(self)
## Every plugin found, in the order found.
var found: Array[PluginInfo] = []
## The plugins running, in load order; one that fails leaves it.
var loaded: Array[PluginInfo] = []
## A race_input filter changed a tick's input byte (InputRouter.tick_input): from then on the launch
## counts as one with a sim plugin (any_sim_plugin_on), whatever the plugin's layers say.
var input_changed := false
## Hook name -> [[order, sequence, Callable, owner id, warned], ...], sorted; replaced, never changed
## in place, so a hook running while one joins or leaves goes on with the list it began with.
var _hooks := {}
## Service id -> [object, owner id].
var _services := {}
## Where the plugins' data folders go: DATA_ROOT, or a temporary folder (use_temp_data); "" none.
var data_root := DATA_ROOT
## use_temp_data: data_root is a temporary folder, made when first asked for.
var _use_temp := false
## The temporary folder of use_temp_data; removed with it by shutdown.
var _temp_dir: DirAccess
var _sequence := 0
## The folders of res://plugins/ there before any archive and those each archive brought: folder ->
## where from.
var _folder_source := {}
## A replay's race option values standing in for the settings' (use_race_options), and who set them.
var _race_options := {}
var _race_options_by := 0
## The menus (set by menus_ready), which plugins switched on live get; null before.
var menus: Menus
## What each plugin changed in the menus' tables (MenuChanges).
var menu_changes := MenuChanges.new()
## The folders discover searched, for discover_new; the archives it saw (mounted or not).
var _dirs := PackedStringArray()
var _archives := {}


func _init(owner: Game, game_settings: GameSettings) -> void:
	game = owner
	settings = game_settings


## The folders searched besides the game's own pack.
static func search_dirs() -> PackedStringArray:
	return PackedStringArray([OS.get_executable_path().get_base_dir().path_join("plugins"), "user://plugins"])


## The plugins of the game's own pack, then those in `dirs` (search_dirs, or --plugins-dir's).
func discover(dirs: PackedStringArray) -> void:
	_dirs = dirs
	for folder in _folders(DEFAULT_DIR):
		_folder_source[folder] = "the game's own files"
		if FileAccess.file_exists(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg")):
			_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), DEFAULT_DIR.path_join(folder), true)
	for base in dirs:
		for folder in _folders(base):
			if FileAccess.file_exists(base.path_join(folder).path_join("plugin.cfg")):
				_add(base.path_join(folder).path_join("plugin.cfg"), base.path_join(folder), false)
		if not DirAccess.dir_exists_absolute(base):
			continue
		var archives := Array(DirAccess.get_files_at(base)).filter(func(f: String) -> bool: return f.get_extension().to_lower() in ["pck", "zip"])
		archives.sort()
		for file in archives:
			_archives[base.path_join(file)] = true
			_mount(base.path_join(file))


## The plugins put in discover's folders since (folders with a plugin.cfg not found yet, archives not
## seen yet: mounted as discover mounts them), found as discover finds them; the new ones.
func discover_new() -> Array[PluginInfo]:
	var before := found.size()
	for base in _dirs:
		for folder in _folders(base):
			var dir := base.path_join(folder)
			if FileAccess.file_exists(dir.path_join("plugin.cfg")) and not found.any(func(i: PluginInfo) -> bool: return i.dir == dir):
				_add(dir.path_join("plugin.cfg"), dir, false)
		if not DirAccess.dir_exists_absolute(base):
			continue
		var archives := Array(DirAccess.get_files_at(base)).filter(func(f: String) -> bool: return f.get_extension().to_lower() in ["pck", "zip"] and not _archives.has(base.path_join(f)))
		archives.sort()
		for file in archives:
			_archives[base.path_join(file)] = true
			_mount(base.path_join(file))
	var out: Array[PluginInfo] = []
	for i in range(before, found.size()):
		var info := found[i]
		info.was_on = info.problem.is_empty() and settings.plugin_enabled(info.id, info.default_on)
		if not info.problem.is_empty():
			_skip(info, info.problem)
		out.append(info)
	return out


## Plugin `info`'s takes_over (PluginInfo): an older plugin's settings become its own once.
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
				if value == true and not settings.has_plugin_switch(info.id):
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
		info.was_on = info.problem.is_empty() and settings.plugin_enabled(info.id, info.default_on)
		if not info.problem.is_empty():
			if info.id.is_empty() or settings.plugin_enabled(info.id, info.default_on):
				_skip(info, info.problem)
			else:
				info.skipped = info.problem
		elif info.was_on:
			pool[info.id] = info
	# without their dependencies, until none is left out
	var changed := true
	while changed:
		changed = false
		for id in pool.keys():
			var info: PluginInfo = pool[id]
			for dep in info.depends:
				if not pool.has(dep):
					_skip(info, "needs plugin %s, %s" % [dep, "which is not loading" if _find(dep) != null else "which is not there"])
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


## A plugin with the "sim" layer is running, or failed after loading (its registry entries stay),
## or one whose game files change a car's, a driver's or the track pieces' race data (sim_reason,
## GameFiles), whatever its layers say, or a race_input filter has changed the race's input
## (input_changed): the race is not vanilla, no high scores.
func any_sim_plugin_on() -> bool:
	if input_changed:
		return true
	for info in found:
		if info.plugin != null and ("sim" in info.layers or not info.sim_reason.is_empty()):
			return true
	return false


## The sim and track plugins loaded (any_sim_plugin_on's plugins, and the "track" layer's): id ->
## replay_version, in load order; what a replay made now needs (ReplayFile's sidecar).
func sim_plugin_versions() -> Dictionary:
	var out := {}
	for info in loaded:
		if _counts_for_replay(info):
			out[info.id] = replay_version(info)
	for info in found:
		if info.plugin != null and not out.has(info.id) and _counts_for_replay(info):
			out[info.id] = replay_version(info)
	return out


## What a replay records for plugin `info`: its version, with " failed" once it failed (its routine
## layers and sim hooks gone, its kinds and game files still there: a race unlike the running one's).
static func replay_version(info: PluginInfo) -> String:
	return info.version + (" failed" if not info.failed.is_empty() else "")


## The values of the options that change the race (PluginInfo.race_options) of each plugin
## sim_plugin_versions names (option_values_of). What a replay made now records.
func race_option_values() -> Dictionary:
	return option_values_of(sim_plugin_versions())


## The race options' values of each plugin `ids` names (id -> anything: a sidecar's plugins, a .TRX's),
## as get_option gives them now (fitted to the option, PluginInfo.fit_value, as get_option gives a
## race option; the race's while one runs): id -> {key: value}, plugins without such options or not
## running left out.
func option_values_of(ids: Dictionary) -> Dictionary:
	var out := {}
	for id: String in ids:
		var info := _find(id)
		if info == null or info.plugin == null:
			continue
		var values := {}
		for spec in info.race_options():
			values[spec["key"]] = info.plugin.get_option(spec["key"])
		if not values.is_empty():
			out[id] = values
	return out


## `values` (race_option_values: a replay's, or the settings' as a race begins) stand in for the
## settings' (get_option) until end_race_options(by) with the same `by` (the race's view); {} for none.
func use_race_options(values: Dictionary, by: Object) -> void:
	_race_options = values.duplicate(true)
	_race_options_by = by.get_instance_id() if by != null else 0


func end_race_options(by: Object) -> void:
	if by != null and by.get_instance_id() == _race_options_by:
		_race_options = {}
		_race_options_by = 0


## The value standing in for option `key` of plugin `id` while a replay plays: [value], [] none.
func race_option(id: String, key: String) -> Array:
	if _race_options.is_empty() or not _race_options.has(id) or not (_race_options[id] as Dictionary).has(key):
		return _NONE
	return [_race_options[id][key]]


## Why recorded race option values `values` (id -> {key: value}) of a replay naming `named` (id ->
## version) cannot be played with the plugins running: values for a plugin it does not name, a value
## an option does not take, an option not there or not changing the race, values for a plugin that
## changes no race now (changes_races: its routine taken off since, unjoin_routine), a race option of
## a named plugin without a value.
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
			# a setting turned off since it was recorded (an option a replay recorded on): what to set, each
			# recorded value the settings no longer have ("Set <label> to <recorded>")
			var before := lines.size()
			for key: String in values[id]:
				if str(info.plugin.get_option(key)) != str(values[id][key]):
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


## Marks plugin `owner` a sim plugin (`why` on its sim_reason, when it has none yet).
func mark_sim(owner: String, why: String) -> void:
	var info := _find(owner)
	if info != null and info.sim_reason.is_empty():
		info.sim_reason = why


## Plugin `owner` no longer a sim plugin when its sim_reason is a routine layer's (SimRegistry's
## "wraps the ..." / "replaces the ...") and nothing of it is left in the sim registry or a sim hook
## (StuntsPlugin.unjoin_routine).
func unmark_sim(owner: String) -> void:
	var info := _find(owner)
	if info == null or not (info.sim_reason.begins_with("wraps the ") or info.sim_reason.begins_with("replaces the ")):
		return
	if sim.owns(owner):
		return
	for hook: String in HOOKS:
		if HOOKS[hook].get("sim", false) and _hooks.get(hook, _NONE).any(func(e: Array) -> bool: return e[3] == owner):
			return
	info.sim_reason = ""


## Hook `hook_name`'s callables in order, each [Callable, owner id] (SimRegistry's car_data filter).
func hook_entries(hook_name: String) -> Array:
	var out := []
	for entry: Array in _hooks.get(hook_name, _NONE):
		out.append([entry[2], entry[3]])
	return out


## Switches plugin `id` on or off for the next start (user://settings.cfg), nothing loaded or
## unloaded now (switch does both).
func set_enabled(id: String, on: bool) -> void:
	settings.set_plugin_enabled(id, on)


## A warning per key of a plugin's `spec` (an entity kind's, a piece's, a camera's) that `keys`
## (name -> the Variant types it may be) does not have, or of a type it does not list; `what` names
## the spec, `owner` the plugin. The spec is used as it is: an unknown key stays, a wrong one reads as
## its default.
static func warn_spec(spec: Dictionary, keys: Dictionary, what: String, owner: String) -> void:
	var tag := "[%s] " % owner if owner != "" else ""
	for k: Variant in spec:
		if not keys.has(k):
			push_warning("%s%s: no key %s (it has %s); left unread." % [tag, what, k, ", ".join(keys.keys())])
		elif not typeof(spec[k]) in keys[k]:
			push_warning("%s%s: %s is a %s, not a %s; its default used." % [tag, what, k, type_string(typeof(spec[k])), " or ".join((keys[k] as Array).map(func(t: int) -> String: return type_string(t)))])


## `owner`, or the plugin whose code runs now when it is "" (acting).
static func owner_or(owner: String) -> String:
	return owner if owner != "" else acting


## Plugin `info` counts for replays and races (sim or track layers, a sim_reason, track pieces): it
## switches only outside a race.
static func changes_races(info: PluginInfo) -> bool:
	return _counts_for_replay(info) or info.has_pieces


## Why plugin `info` cannot be switched now, "" when it can: a race is there (Game.in_race) and it
## changes races (changes_races).
func switch_problem(info: PluginInfo) -> String:
	if game != null and game.in_race() and changes_races(info):
		return "switches only outside a race"
	return ""


## Plugin `info` switched on or off now, and so in settings.cfg for the next start (saved at once).
## On: read again, made with any plugin on that waited for it, _plugin_loaded, then menus_ready with
## the menus there. Off: the plugins depending on it first, the last loaded first, each unloaded (see
## the header). Then Game.plugins_changed (the screen's files, the Options menu's buttons, the cars
## picked). Nothing when switch_problem says why not.
func switch(info: PluginInfo, on: bool) -> void:
	if not switch_problem(info).is_empty() or info.id.is_empty():
		return
	settings.set_plugin_enabled(info.id, on)
	info.was_on = on
	if on:
		if info.plugin == null:
			info.refresh()
			info.skipped = ""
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
		_unload(info)
		if game != null:
			game.plugins_changed()


## `wanted` and the plugins waiting for a dependency (skipped "needs plugin ..."), those on, not
## loaded and without a problem that can load now (their dependencies loaded), loaded as load_enabled
## orders them, then each one's menus_ready; again until no more load.
func load_waiting(wanted: Array[PluginInfo]) -> void:
	var made: Array[PluginInfo] = []
	var changed := true
	while changed:
		changed = false
		var pool := {}
		for info in found:
			if info.plugin == null and info.problem.is_empty() and settings.plugin_enabled(info.id, info.default_on) and (info in wanted or info.skipped.begins_with("needs plugin")):
				pool[info.id] = info
		for id in pool.keys():
			var info: PluginInfo = pool[id]
			for dep in info.depends:
				var d := _find(dep)
				if (d == null or d.plugin == null or not d.failed.is_empty()) and not pool.has(dep):
					info.skipped = "needs plugin %s, %s" % [dep, "which is not loading" if d != null else "which is not there"]
					pool.erase(id)
					break
		for info in _ordered(pool):
			info.skipped = ""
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
			# a menu_song hook: the song playing now through it, as a launch with it on plays it
			# (and as _unload plays it again without it)
			if _hooks.get("menu_song", _NONE).any(func(e: Array) -> bool: return e[3] == info.id):
				song_again = true
		if song_again and menus != null and menus.song.size() == 3:
			game.sounds.play_song(menus.song)


## The plugins loaded that depend on `info`, directly or through others: the last loaded first.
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


## Where `info` is in load order (a failed one, out of loaded, by the order found after them).
func _load_index(info: PluginInfo) -> int:
	var at := loaded.find(info)
	return at if at >= 0 else loaded.size() + found.find(info)


## Plugin `info` taken out (switch's off; see the header): _plugin_unloading, then everything it
## owns, its menu changes put back, its object let go.
func _unload(info: PluginInfo) -> void:
	var plugin := info.plugin
	if plugin == null:
		return
	var was := acting
	acting = info.id
	plugin._plugin_unloading()
	acting = was
	var song_hook: bool = _hooks.get("menu_song", _NONE).any(func(e: Array) -> bool: return e[3] == info.id)
	if menus != null:
		menu_changes.undo(menus, info.id)
	for hook_name in _hooks.keys():
		_hooks[hook_name] = _hooks[hook_name].filter(func(e: Array) -> bool: return e[3] != info.id)
	if not joined("race_input"):
		input_changed = false
	for id in _services.keys():
		if _services[id][1] == info.id:
			_services.erase(id)
	sim.unload_owner(info.id)
	track.remove_owner(info.id)
	if game != null:
		game.views.remove_owner(info.id)
		game.sounds.remove_owner(info.id)
		if game.input != null:
			game.input.remove_owner(info.id)
		if game.controllers != null:
			game.controllers.remove_owner(info.id)
	CarPaint.remove_owner(info.id)
	GameFiles.remove_plugin(info)
	loaded.erase(info)
	plugin.host = null
	info.plugin = null
	info.reset_runtime()
	if game != null and game.sound != null and game.sounds.find(game.sound_card).is_empty():
		# its card was on: the game's own, as the next launch picks it
		game.switch_card(settings.sound_card(), int(menus.config["music"]) if menus != null else 1, int(menus.config["sound_effects"]) if menus != null else 1)
		song_hook = true
	if song_hook and game != null and menus != null and menus.song.size() == 3:
		game.sounds.play_song(menus.song)
	print("Plugin %s switched off." % info.id)


## menus_ready with `the_menus`: each plugin's callable awaited in turn, what it changes in the menus'
## tables recorded as its own (MenuChanges). Game, before the title.
func menus_ready(the_menus: Menus) -> void:
	menus = the_menus
	for entry: Array in _hooks.get("menus_ready", _NONE):
		await _run_owned(entry, [menus])


## A hook entry's callable awaited with `args` as its plugin's code (acting), its menu changes
## recorded.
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


## The menus' tables before a callable of hook `hook_name` runs (MenuChanges.snapshot), so that what
## it changes there is its plugin's (_menus_after); {} before the menus are made, without an owner,
## and for the hooks of each frame or tick (_UNRECORDED, the sim ones).
func _menus_before(hook_name: String, owner: String) -> Dictionary:
	if menus == null or owner.is_empty() or hook_name in _UNRECORDED or HOOKS[hook_name].get("sim", false):
		return {}
	return MenuChanges.snapshot(menus)


## What changed in the menus' tables since `before` (_menus_before) recorded as `owner`'s.
func _menus_after(before: Dictionary, owner: String) -> void:
	if menus != null and not before.is_empty():
		menu_changes.record(menus, before, owner)


func is_enabled(id: String) -> bool:
	for info in found:
		if info.id == id:
			return settings.plugin_enabled(id, info.default_on)
	return settings.plugin_enabled(id)


## The game has hook `hook_name` (HOOKS).
func has_hook(hook_name: String) -> bool:
	return HOOKS.has(hook_name)


## Hook `hook_name`'s kind (AWAIT, CALL or FILTER), "" when there is no such hook.
func hook_kind(hook_name: String) -> String:
	return str(HOOKS[hook_name]["kind"]) if HOOKS.has(hook_name) else ""


## The game has feature `feature` (FEATURES).
func has_feature(feature: String) -> bool:
	return FEATURES.has(feature)


## Joins hook `hook_name` with `fn` at `order` (lower first; equal orders in the order joined), for
## plugin `owner` (its id; the callable's plugin when "", else the plugin whose code runs now,
## owner_or). A name not in HOOKS warns and joins nothing (false). The same callable may join twice
## and then runs twice.
func add_hook(hook_name: String, fn: Callable, order := 0, owner := "") -> bool:
	if owner.is_empty() and fn.get_object() is StuntsPlugin:
		owner = (fn.get_object() as StuntsPlugin).info.id
	owner = owner_or(owner)
	if not HOOKS.has(hook_name):
		var near := _nearest_hook(hook_name)
		push_warning("%sno hook named \"%s\"%s; not joined." % ["[%s] " % owner if owner != "" else "", hook_name, " (did you mean %s?)" % near if near != "" else ""])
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


## Hook `hook_name` has callables joined (the core skips making its arguments when none is).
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
			var was := acting
			acting = entry[3]
			fn.callv(args)
			acting = was
			_menus_after(before, entry[3])


## FILTER hook `hook_name`: `value` through each callable in turn (fn(value, args...) returns the
## value, changed or not); the last one's. A bool hook stops at once with false when a callable turns
## true to false (a veto); a false kept false goes on to the next. A callable that returns nothing, or
## a value of another type, is passed over (warned once); a number comes back as the type it went in
## as.
func filter_hook(hook_name: String, value: Variant, args := []) -> Variant:
	assert(hook_kind(hook_name) == FILTER, "filter_hook of %s, not a FILTER hook" % hook_name)
	for entry: Array in _hooks.get(hook_name, _NONE):
		var fn: Callable = entry[2]
		if not fn.is_valid():
			continue
		var before: Variant = value
		var tables := _menus_before(hook_name, entry[3])
		var was := acting
		acting = entry[3]
		var out: Variant = fn.callv([value] + args)
		acting = was
		_menus_after(tables, entry[3])
		var t := typeof(value)
		var u := typeof(out)
		if u == t:
			value = out
		elif (t == TYPE_INT or t == TYPE_FLOAT) and (u == TYPE_INT or u == TYPE_FLOAT):
			value = int(out) if t == TYPE_INT else float(out)
		elif not entry[4]:
			entry[4] = true
			push_warning("%sfilter hook %s: returned %s for a %s; passed over." % ["[%s] " % entry[3] if entry[3] != "" else "", hook_name, type_string(u), type_string(t)])
		if t == TYPE_BOOL and before and not value:
			return false
	return value


## Publishes `object` as service `id` for the other plugins, for plugin `owner`; the first to provide
## an id keeps it (false, with a warning, for the others). `owner` "": the plugin whose code runs now
## (owner_or).
func provide(id: String, object: Object, owner := "") -> bool:
	owner = owner_or(owner)
	if _services.has(id):
		push_warning("%sservice %s is already provided by %s; not replaced." % ["[%s] " % owner if owner != "" else "", id, _services[id][1]])
		return false
	_services[id] = [object, owner]
	return true


## Service `id`'s object, null when none provides it.
func service(id: String) -> Object:
	var entry: Array = _services.get(id, _NONE)
	return entry[0] if not entry.is_empty() else null


## The plugins' data folders in a temporary folder (a scripted launch), made when a plugin first
## asks for its folder and removed by shutdown.
func use_temp_data() -> void:
	_use_temp = true
	data_root = ""


## Plugin `id`'s own folder (data_root/<id>), made when not there; "" when there is none.
func data_dir(id: String) -> String:
	if _use_temp and _temp_dir == null and not id.is_empty():
		_use_temp = false
		_temp_dir = DirAccess.create_temp("stunts_plugin_data")
		data_root = _temp_dir.get_current_dir() if _temp_dir != null else ""
	if data_root.is_empty() or id.is_empty():
		return ""
	var dir := data_root.path_join(id)
	if not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK:
			push_warning("[%s] its data folder %s could not be made (error %d)." % [id, dir, err])
			return ""
	return dir


## Plugin `info` taken out: it cannot work (`why`, shown on the Plugins page). Its hooks, services and
## sim routine layers go (a race made from now on runs without them); its object stays (info.plugin),
## so its entity and attachment kinds, state and game files still work.
func fail(info: PluginInfo, why: String) -> void:
	if not info.failed.is_empty():
		return
	info.failed = why if why != "" else "failed"
	push_warning("[%s] failed: %s." % [info.id, info.failed])
	for hook_name in _hooks:
		_hooks[hook_name] = _hooks[hook_name].filter(func(e: Array) -> bool: return e[3] != info.id)
	for id in _services.keys():
		if _services[id][1] == info.id:
			_services.erase(id)
	sim.remove_owner(info.id)
	loaded.erase(info)


## The game quits (after game_quit): the hooks and services gone, each plugin's object let go (it and
## the host hold each other), the temporary data folder and what is in it removed. Nothing runs after.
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
			info.plugin.host = null
			info.plugin = null
	GameFiles.clear_plugins()
	_temp_dir = null  # DirAccess.create_temp's folder goes with its DirAccess
	_use_temp = false
	data_root = ""


func _add(cfg_path: String, from: String, default: bool) -> void:
	var info := PluginInfo.read(cfg_path, from, default)
	var other := _find(info.id)
	if other != null and info.problem.is_empty():
		info.problem = "the id %s is taken by %s" % [info.id, other.source]
	found.append(info)


## A .pck / .zip mounted when its plugins/<folder>/s are all new; its plugins found. Otherwise not
## mounted, and listed as broken.
func _mount(file: String) -> void:
	var listing: Variant = archive_files(file)
	if listing == null:
		found.append(PluginInfo.broken(file, "the archive could not be read"))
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
		if _folder_source.has(folder) or DirAccess.dir_exists_absolute(DEFAULT_DIR.path_join(folder)):
			var owner: String = _folder_source.get(folder, "another pack")
			found.append(PluginInfo.broken(file, "its folder plugins/%s/ is already there (from %s); not mounted" % [folder, owner]))
			return
	if not ProjectSettings.load_resource_pack(file, false):
		found.append(PluginInfo.broken(file, "the archive could not be mounted"))
		return
	for folder in folders:
		_folder_source[folder] = file
	with_cfg.sort()
	for folder in with_cfg:
		_add(DEFAULT_DIR.path_join(folder).path_join("plugin.cfg"), file, false)


## The paths in a .zip or .pck (as they mount under res://), or null when it cannot be read: a .pck
## of pack format 2 or 3 with its directory not encrypted.
static func archive_files(file: String) -> Variant:
	if file.get_extension().to_lower() == "zip":
		var zip := ZIPReader.new()
		if zip.open(file) != OK:
			return null
		var files := zip.get_files()
		zip.close()
		return files
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or f.get_length() < 32 or f.get_32() != PCK_MAGIC:
		return null
	var version := f.get_32()
	f.get_32()  # Godot's major, minor and patch version
	f.get_32()
	f.get_32()
	var pack_flags := f.get_32()
	f.get_64()  # the files' base
	if version == 3:
		f.seek(f.get_64())  # the directory
	elif version == 2:
		for i in 16:
			f.get_32()  # reserved
	else:
		return null
	if pack_flags & 1 != 0:
		return null  # an encrypted directory
	var count := f.get_32()
	var out := PackedStringArray()
	for i in count:
		var length := f.get_32()
		if f.eof_reached() or length > 4096 or f.get_position() + length > f.get_length():
			return null
		out.append(f.get_buffer(length).get_string_from_utf8())
		f.get_64()  # offset, size, md5, flags
		f.get_64()
		f.get_buffer(16)
		f.get_32()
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


## The pool's plugins, each after its depends and after (those in the pool) and before those it
## comes before; the order found among the rest. The plugins of a circle are skipped; the order
## against them is dropped for the others (a dependency's is _instantiate's to report).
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
			_skip(info, "needs plugin %s, which did not load" % dep)
			return
	# an exported pack's script is there as a compiled one behind a remap (ResourceLoader finds it)
	if not FileAccess.file_exists(info.entry_path()) and not ResourceLoader.exists(info.entry_path()):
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
	plugin.host = self
	plugin.info = info
	plugin.game = game
	info.plugin = plugin
	loaded.append(info)
	for folder in info.data:
		GameFiles.add_folder(info, info.dir.path_join(folder), true)
	for folder in info.data_below:
		GameFiles.add_folder(info, info.dir.path_join(folder), false)
	var before := MenuChanges.snapshot(menus) if menus != null else {}
	var was := acting
	acting = info.id
	plugin._plugin_loaded()
	acting = was
	if menus != null:
		menu_changes.record(menus, before, info.id)
	if not info.failed.is_empty():
		return
	var methods := script.get_script_method_list()
	for hook in HOOKS:
		if plugin.has_method("_" + hook):
			if not _takes_args(methods, "_" + hook, hook_arity(hook)):
				push_warning("[%s] method _%s does not take the hook's %d argument(s) (%s); not joined." % [info.id, hook, hook_arity(hook), HOOKS[hook]["args"]])
				continue
			var fn := Callable(plugin, "_" + hook)
			# joined already with add_hook (another order): not again
			if not _hooks.get(hook, _NONE).any(func(e: Array) -> bool: return e[2] == fn):
				add_hook(hook, fn, 0, info.id)
	for method in methods:
		var method_name := str(method["name"])
		if method_name.begins_with("_") and not HOOKS.has(method_name.substr(1)) and not method_name in NOT_HOOKS:
			var near := _nearest_hook(method_name.substr(1))
			if near != "":
				push_warning("[%s] method %s matches no hook (did you mean _%s?)." % [info.id, method_name, near])


## The number of arguments hook `hook_name`'s callables are called with: HOOKS' args, which for a
## FILTER hook already start with its value (run_hook, call_hook, filter_hook, SimPlugins' stages,
## SimRegistry.filter_car).
static func hook_arity(hook_name: String) -> int:
	var args := str(HOOKS[hook_name]["args"]).strip_edges()
	return 0 if args.is_empty() else args.count(",") + 1


## Method `method_name` of `methods` (get_script_method_list: the script's own first, then its base
## scripts') can be called with `count` arguments (true for a variadic one, and when it is not a
## script method).
static func _takes_args(methods: Array, method_name: String, count: int) -> bool:
	for m: Dictionary in methods:
		if str(m["name"]) != method_name:
			continue
		var most: int = (m["args"] as Array).size()
		var least: int = most - (m.get("default_args", []) as Array).size()
		return (int(m.get("flags", 0)) & METHOD_FLAG_VARARG) != 0 or (count >= least and count <= most)
	return true


## The hook `name` is most likely a typo of (at most two letters off), else "".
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


func _skip(info: PluginInfo, why: String) -> void:
	info.skipped = why
	push_warning("Plugin %s (%s) not loaded: %s." % [info.name if info.id.is_empty() else info.id, info.source, why])
