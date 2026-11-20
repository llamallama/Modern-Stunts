class_name Game
extends Node
## The program: the menus (Menus on a MenuScreen) and, between them, a race (TrackView). Launched
## with any flag besides --data-dir and --window it goes straight to TrackView with those flags,
## as the debug tools and the flags that choose a car, opponent or track need.
## On the way to the menus: user://settings.cfg (GameSettings: music, sound effects, sound card,
## window), then the screen and the sound, then Chocolate Stunts' pictures
## (UpdatedGraphics), then the plugins (PluginHost; the screen's palette, font
## and pointer read again whenever their game files (GameFiles) changed, after the plugins load,
## after menus_ready and when a plugin asks for the palette), then the menus; the
## Extras button goes into the Options menu when a plugin added an entry to Menus.extras or more
## Options buttons than it shows (Menus.options_overflow). --sound
## overrides the saved card and --window (debug) the saved window, for that launch only; the window
## as it is at the end is saved otherwise. The direct race loads neither. The window_fullscreen
## action (F11 by default; InputRouter) and Options -> Graphics (GraphicsMenu) switch between full
## screen and the window it left (toggle_fullscreen).
## A scripted launch (--input-script, --rpl, --rpl-play, Godot's --write-movie or --fixed-fps, or the
## headless display) reads and writes no settings file, takes no controller and loads no plugins: the default settings,
## in memory only, unless --settings=PATH names a file to use instead; no plugins unless
## --plugins-dir=PATH names a folder. --plugins-dir=PATH on any launch searches that folder (and
## the game's own res://plugins/) instead of plugins/ beside the executable and user://plugins/.
## A scripted launch's plugins keep their data in a temporary folder (PluginHost.use_temp_data).
## Plugins fill `views` (ViewRegistry: the race's picture and the menus' renderers, cameras,
## post-process passes over the whole picture) and `sounds` (SoundRegistry: the sound cards, plugin
## sounds, menu songs); every race gets them. A sound card a plugin brings, kept in settings.cfg, is
## made once the plugins are loaded (the AdLib until then).
## The plugins hear of the races (PluginHost.HOOKS, CALL notifications with a read-only Dictionary):
## race_start (run_game), race_restart (Re-Start Driving), race_resume (Continue Driving), race_end
## (the drive's end or the demo's), replay_start (Load Replay, View Replay, the demo); and game_quit,
## once, before the game quits, after which the plugins are let go (PluginHost.shutdown).
## Input: one InputRouter (`input`, made with the settings before the screen; its keys kept in
## settings.cfg) feeds the menus (MenuScreen) and every race (TrackView.router); its hooks run once
## the plugins are loaded (they add their actions in _plugin_loaded).

const TRACK_VIEW := preload("res://track_view.tscn")
## Flags that still show the menus.
const MENU_FLAGS := ["data-dir", "window", "rpl", "rpl-play", "input-script", "sound", "settings", "plugins-dir"]
## Flags of a scripted launch (no user settings, no plugins).
const SCRIPTED_FLAGS := ["input-script", "rpl", "rpl-play"]
## Godot's own command line options of a scripted launch (captures).
const SCRIPTED_ENGINE_ARGS := ["--write-movie", "--fixed-fps"]

var _screen: MenuScreen
var _race: TrackView
## The split screen holding _race (SplitView), null while the race is alone in the window.
var _split: SplitView
## The program's sound (audio_load_driver at the start, as main does): the menus' songs and every
## race's sounds, so the music and sound effect switches last; null without the native library.
var sound: SoundBackend
## cameramode: a global of the original, kept from race to race for the idle demo, which takes the
## next one each time.
var cameramode := 0
## backlights_paint_override: the colour of the back lights (material 0x2D) of a shape drawn outside
## a race (the intro's car): 0 at the start, 0x2D after the car menu, 0x2E after a race.
var backlights := 0
var _sound_player := SoundPlayer.new()
## What is kept from launch to launch (read on the way to the menus).
var settings := GameSettings.new()
## The plugins found and running; null on the direct way to a race.
var plugins: PluginHost
## The race's picture as tables plugins add to (ViewRegistry), and the sound's (SoundRegistry).
var views := ViewRegistry.new()
var sounds := SoundRegistry.new()
## The id of `sound` in `sounds` ("ad", "mt" or a plugin's).
var sound_card := "ad"
## The window was given by --window: it is not saved.
var _window_from_flag := false
## The window's mode before window_fullscreen made it full screen (maximized or windowed).
var _mode_before_fullscreen := Window.MODE_MAXIMIZED
## Every input as named actions (InputRouter): the menus' and the races'.
var input: InputRouter
## The game controllers (Controllers), made after `input`; null in a scripted launch, which takes no
## controller.
var controllers: Controllers
## What the plugins are told about the race on screen (race_start ...), set when it is made.
var _race_about := {}
## game_quit has run.
var _quit_told := false
## GameFiles.version when the screen's palette, font and pointer were last read.
var _files_version := -1


func _ready() -> void:
	# the system pointer stays hidden everywhere: the menus draw their own, a race shows none
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	var flags := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.substr(2).split("=", true, 1)
			flags[parts[0]] = parts[1] if parts.size() > 1 else true
	if Debug.ENABLED and flags.has("input-script"):
		# --input-script=FILE: keyboard and mouse input from a command file (game/input_script.gd)
		add_child(InputScript.new(str(flags["input-script"])))
	var direct := false
	for name in flags:
		if not name in MENU_FLAGS:
			direct = true
	if direct:
		add_child(TRACK_VIEW.instantiate())
		return
	var dir := str(flags.get("data-dir", OS.get_environment("STUNTS_DIR")))
	if dir.is_empty() or dir == "true" or not FileAccess.file_exists(dir.path_join("GAME1.P3S")):
		push_error("Give the original Stunts game folder: --data-dir=PATH (or env STUNTS_DIR).")
		get_tree().quit(1)
		return
	var scripted := DisplayServer.get_name() == "headless"
	for name in SCRIPTED_FLAGS:
		scripted = scripted or flags.has(name)
	for arg in OS.get_cmdline_args():
		scripted = scripted or arg in SCRIPTED_ENGINE_ARGS
	if flags.get("settings") is String:
		settings.path = str(flags["settings"])
	elif scripted:
		settings.path = ""
	settings.load_file()
	if Debug.ENABLED and flags.has("window"):
		_window_from_flag = true
		var size: PackedStringArray = str(flags["window"]).split("x")
		if size.size() == 2:
			get_window().mode = Window.MODE_WINDOWED
			get_window().size = Vector2i(int(size[0]), int(size[1]))
	else:
		_apply_window()
	GameFiles.setup(dir)
	_files_version = GameFiles.version
	var pvs := ResFile.load_file(dir.path_join("SDMAIN.PVS"))
	if pvs == null or not pvs.chunks.has("!pal"):
		push_error("SDMAIN.PVS with its palette is missing from the Stunts game folder: %s" % dir)
		get_tree().quit(1)
		return
	input = InputRouter.new(settings)
	add_child(input)
	if not scripted:
		controllers = Controllers.new(self, input, settings)
		input.controllers = controllers
	_screen = MenuScreen.new()
	_screen.input = input
	add_child(_screen)
	_screen.setup(dir, StuntsData._parse_palette(pvs.chunks["!pal"]))
	sound = Sound.new(dir, Sound.NATIVE, false, str(flags.get("sound", settings.sound_card())))
	sound_card = SoundRegistry.id_of(sound, "ad")
	sounds.game = self
	ViewRegistry.current = views
	UpdatedGraphics.register(views, dir, _screen.palette)
	views.attach_post(self, _race_on_screen)
	var music := sound.toggle_music() if settings.music() == 0 else 1
	var effects := sound.toggle_effects() if settings.effects() == 0 else 1
	if sound.ok:
		_sound_player.build(self, sound)
	plugins = PluginHost.new(self, settings)
	if controllers != null:
		plugins.provide("controller.rumble", controllers, "")
	if scripted:
		plugins.use_temp_data()
	if flags.get("plugins-dir") is String:
		plugins.discover(PackedStringArray([str(flags["plugins-dir"])]))
	elif not scripted:
		plugins.discover(PluginHost.search_dirs())
	plugins.load_enabled()
	input.host = plugins
	_sync_files()
	_show_menus(true)
	var menus := Menus.new(_screen, self)
	menus.config["music"] = music
	menus.config["sound_effects"] = effects
	var saved_card := settings.sound_backend()
	if not flags.has("sound") and not saved_card in GameSettings.CARDS and sounds.available(saved_card):
		switch_card(saved_card, music, effects)  # a plugin's card, kept
	await plugins.menus_ready(menus)
	_sync_files()
	_plugin_buttons(menus)
	if Debug.ENABLED and flags.has("rpl"):
		# --rpl=FILE (debug): the replay as the options' Load Replay plays it, then the menus;
		# --rpl-play plays it from its start at once
		var replay := ReplayFile.load_file(str(flags["rpl"]))
		if replay != null and not await menus.replay_refused(replay):
			menus.replay_play_at_once = flags.has("rpl-play")
			await menus.play_replay(replay)
	await menus.run()
	_sound_player.stop()
	_remember_window()
	_tell_quit()
	get_tree().quit()


## window_fullscreen pressed (InputRouter runs first): toggle_fullscreen.
func _process(_delta: float) -> void:
	if input != null and input.just_pressed("window_fullscreen"):
		toggle_fullscreen()


func is_fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


## Full screen, or back to the window it left (the window_fullscreen key, Options -> Graphics); kept
## in settings.cfg when the game ends, as any window is. Nothing on the headless display.
func toggle_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	if is_fullscreen():
		window.mode = _mode_before_fullscreen
	else:
		_mode_before_fullscreen = Window.MODE_MAXIMIZED if window.mode == Window.MODE_MAXIMIZED else Window.MODE_WINDOWED
		window.mode = Window.MODE_FULLSCREEN


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and plugins != null:
		_remember_window()
		_tell_quit()


func _exit_tree() -> void:
	if plugins != null:
		plugins.shutdown()


## The game folder ("" on the direct way to a race).
func data_dir() -> String:
	return _screen.data_dir if _screen != null else ""


## The game's palette (SDMAIN.PVS "!pal", a plugin's as soon as its game files are there).
func palette() -> PackedColorArray:
	_sync_files()
	return _screen.palette if _screen != null else PackedColorArray()


## The screen's palette, font and pointer read again when the game files changed since (a
## plugin's layer, GameFiles.version); a palette that cannot be read keeps the one before.
func _sync_files() -> void:
	if _screen == null or _files_version == GameFiles.version:
		return
	_files_version = GameFiles.version
	var pvs := ResFile.load_file(_screen.data_dir.path_join("SDMAIN.PVS"))
	var pal := StuntsData._parse_palette(pvs.chunks["!pal"]) if pvs != null and pvs.chunks.has("!pal") else _screen.palette
	_screen.reload_files(pal)


## Plugins switched on or off live (PluginHost.switch): the screen's files read again, the Options
## menu's Plugins and Extras buttons as there are plugins and Extras entries, and a car picked that is
## no longer there (a plugin's) back to the default one (config's).
func plugins_changed() -> void:
	_sync_files()
	var menus := plugins.menus if plugins != null else null
	if menus == null:
		return
	_plugin_buttons(menus)
	var ids := StuntsData.car_ids(data_dir())
	if not str(menus.config["car"]) in ids:
		menus.config["car"] = "COUN"
		menus.config["paint"] = 0
	if str(menus.config["opp_car"]) != "" and not str(menus.config["opp_car"]) in ids:
		menus.config["opp_car"] = menus.config["car"]
		menus.config["opp_paint"] = 0


## The Options menu's Plugins button (just above Done) when any plugin is found, and its Extras button
## (before Plugins) while Menus.extras or Menus.options_overflow has an entry.
func _plugin_buttons(menus: Menus) -> void:
	var at := menus.options_buttons.find_custom(func(b: Dictionary) -> bool: return b.get("id", "") == "plugins" and not b.has("run"))
	if at < 0 and not plugins.found.is_empty() and menus.screens.has("plugins"):
		menus.add_option({"id": "plugins"}, "done")
	var extras := menus.options_buttons.find_custom(func(b: Dictionary) -> bool: return b.get("id", "") == "extras" and b.get("core", false))
	var want := not menus.extras_entries().is_empty() and menus.screens.has("extras")
	if want and extras < 0:
		menus.add_option({"id": "extras", "core": true, "label": "Extras", "run": func(_menu: OptionsMenu, cfg: Dictionary) -> Variant: return await menus.open("extras", cfg)}, "plugins")
	elif not want and extras >= 0:
		menus.options_buttons.remove_at(extras)


## A race is there (driven, its replay panel, or kept for View Replay after it): plugins that change
## races do not switch then (PluginHost.switch_problem).
func in_race() -> bool:
	return _race != null and is_instance_valid(_race)


## The plugins' game_quit, once, then the plugins let go; a race still there (the window closed during
## one) stops first, so that no tick before the quit calls a routine of a plugin let go.
func _tell_quit() -> void:
	if controllers != null and not _quit_told:
		controllers.quit()
	if plugins != null and not _quit_told:
		_quit_told = true
		plugins.call_hook("game_quit")
		if in_race():
			_race.process_mode = Node.PROCESS_MODE_DISABLED
			free_race()
		plugins.shutdown()


## The plugins' race notification `hook` (race_start ...): _race_about with `extra`, read-only.
func _tell(hook: String, extra := {}) -> void:
	if controllers != null:
		controllers.race_event(hook)
	if plugins == null:
		return
	var about := _race_about.duplicate()
	about.merge(extra, true)
	about.make_read_only()
	plugins.call_hook(hook, [about])


## The player's end in the race on screen as it happens (RaceState.end_kind: 1 crash, 2 into water,
## 3 finish, 4 Esc, the time limit or a full replay buffer; 0 none, or no race), for plugins that act
## at the moment (race_end comes once the drive is over).
func race_end_kind() -> int:
	if _race == null or not is_instance_valid(_race) or _race.race == null:
		return 0
	return _race.race.state.end_kind


## race_end: the drive's end, or the demo's.
func _tell_end() -> void:
	var state: RaceState = _race.race.state if _race.race != null else null
	var kind := state.end_kind if state != null else 0
	_tell("race_end", {"replay": _race.demo, "end_kind": kind, "finished": kind == 3, "ticks": state.game_frame if state != null else 0})


## The saved window (GameSettings): maximized as the project starts it, windowed at its size, or
## fullscreen.
func _apply_window() -> void:
	match settings.window_mode():
		"fullscreen":
			get_window().mode = Window.MODE_FULLSCREEN
		"windowed":
			get_window().mode = Window.MODE_WINDOWED
			var size := settings.window_size()
			if size.x > 0 and size.y > 0:
				get_window().size = size


## The window as it is now saved, unless --window gave it or there is none to see.
func _remember_window() -> void:
	if _window_from_flag or DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	match window.mode:
		Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN:
			settings.set_window("fullscreen", Vector2i.ZERO)
		Window.MODE_MAXIMIZED:
			settings.set_window("maximized", Vector2i.ZERO)
		Window.MODE_WINDOWED:
			settings.set_window("windowed", window.size)


## The Options menu's sound card (a deviation: the original picks it only at launch, with /s): the
## sound stopped, backend `card` of `sounds` ("ad", "mt" or a plugin's; the AdLib when that fails) in
## Game.sound (its id in sound_card), the music and sound effect switches `music` and `effects` (1 on)
## set on it, then playing.
func switch_card(card: String, music: int, effects: int) -> void:
	_sound_player.stop()
	if sound != null:
		sound.end_race()
	var next := sounds.make(card, _screen.data_dir)
	if (next == null or not next.ok) and card != "ad":
		push_error("No sound with %s (see the warning above)." % card)
		next = Sound.new(_screen.data_dir)
		card = "ad"
	sound = next
	sound_card = SoundRegistry.id_of(sound, card)
	if music == 0:
		sound.toggle_music()
	if effects == 0:
		sound.toggle_effects()
	if sound.ok:
		_sound_player.build(self, sound)


func _show_menus(on: bool) -> void:
	_screen.visible = on
	_screen.set_process_input(on)
	input.menus_on = on


## A race's picture is on screen: driven, or under the menus' see-through screen (the replay panel);
## the post-process passes' scope.
func _race_on_screen() -> bool:
	return _race != null and (not _screen.visible or _screen.is_see_through())


## The config's track file (FileSelect.file_path), else the name in the game folder.
func _track_file(config: Dictionary) -> String:
	var path := Menus.track_file(_screen.data_dir, config)
	return path if path != "" else _screen.data_dir.path_join(str(config["track"]) + ".TRK")


## run_game: the race with this gameconfig, until it is over or the player leaves it. The race stays
## on screen (frozen) under the menus' see-through screen, as the original's screen still shows it,
## until free_race; returns it.
func run_game(config: Dictionary) -> TrackView:
	free_race()
	_race = TRACK_VIEW.instantiate()
	_race.launch_flags = {
		"data-dir": _screen.data_dir,
		"track": _track_file(config),
		"car": config["car"],
		"paint": str(config["paint"]),
		"transmission": str(config["transmission"]),
	}
	if int(config["opponent"]) != 0:
		_race.launch_flags["opponent"] = str(config["opponent"])
		_race.launch_flags["opp-car"] = config["opp_car"]
		_race.launch_flags["opp-paint"] = str(config["opp_paint"])
		if bool(config.get("human_opponent", false)):
			_race.launch_flags["human-opponent"] = "1"  # the opponent menu's second player (Race.human_opponent)
	if config.get("track_data") is Track:
		_race.track_data = config["track_data"]  # a replay's track, from its file
	_give_tables(_race)
	_race.from_menu = true
	_race.sound = sound
	_race.router = input
	var opponent := int(config["opponent"])
	_race_about = {
		"track": str(config["track"]), "track_file": "" if config.get("track_data") is Track else _track_file(config),
		"car": str(config["car"]), "opponent": opponent, "opponent_car": str(config["opp_car"]) if opponent != 0 else "",
		"replay": false, "demo": false,
	}
	_add_race(opponent != 0 and bool(config.get("human_opponent", false)))
	_tell("race_start")
	return await _until_left()


## run_game with a replay file loaded (game_recordedframes not 0): the replay's track, cars and
## inputs, run through to its end, where it stands stopped under the menus' see-through screen
## (the replay panel's). Returns the race at once; the panel drives it.
func run_replay(replay: ReplayFile, carry := {}) -> TrackView:
	_new_replay_race(replay)
	_race.replay_carry = carry
	_add_race(replay.opponent != 0 and replay.human_opponent)
	_tell("replay_start")
	_race.set_process_unhandled_input(false)
	_screen.video.reset_clip()
	_screen.video.show_layer(0, 0, 320, 200)
	_screen.set_see_through(true)
	_show_menus(true)
	return _race


## run_game with idle_expired: the demo replay played in camera mode `camera_mode` (TrackView.demo)
## until a key, a mouse button or its end; returns the race then.
func run_demo(replay: ReplayFile, camera_mode: int) -> TrackView:
	_new_replay_race(replay)
	_race.demo = true
	_race.demo_camera = camera_mode
	_race_about["demo"] = true
	_add_race(replay.opponent != 0 and replay.human_opponent)
	_tell("replay_start")
	return await _until_left()


## A race for a replay file: its track, cars and inputs.
func _new_replay_race(replay: ReplayFile) -> void:
	free_race()
	_race = TRACK_VIEW.instantiate()
	_race.replay = replay
	_race.launch_flags = {
		"data-dir": _screen.data_dir,
		"car": replay.player_car,
		"paint": str(replay.player_paint),
		"transmission": str(replay.player_transmission),
	}
	if replay.opponent != 0:
		_race.launch_flags["opponent"] = str(replay.opponent)
		_race.launch_flags["opp-car"] = replay.opponent_car
		_race.launch_flags["opp-paint"] = str(replay.opponent_paint)
		if replay.human_opponent:
			_race.launch_flags["human-opponent"] = "1"
	_give_tables(_race)
	_race.from_menu = true
	_race.sound = sound
	_race.router = input
	_race_about = {
		"track": replay.track_name, "track_file": "", "car": replay.player_car, "opponent": replay.opponent,
		"opponent_car": replay.opponent_car if replay.opponent != 0 else "", "replay": true, "demo": false,
	}


## The Replay Menu's Load REPLAY (loc_2450A): the file's track, cars and opponent in place of the
## race shown (track_setup; the cars and the opponent's route again: here a new race), the globals of
## the replay before kept (TrackView.replay_carry), stopped at its first tick. Returns the race at
## once; the replay panel drives it.
func load_replay(replay: ReplayFile) -> TrackView:
	var carry := _race.replay_globals()
	# the race before goes at once, so the new one's camera is the only one
	var shown := _race_node()
	remove_child(shown)
	shown.queue_free()
	_race = null
	_split = null
	return run_replay(replay, carry)


## The answer to "rbf" (the replay buffer is full): the drive goes on, or ends for the replay panel;
## either way until it is left again.
func answer_buffer_full(stop: bool) -> TrackView:
	_screen.set_see_through(false)
	_show_menus(false)
	_race.answer_buffer_full(stop)
	if stop:
		_tell_end()
		_after_left()
		return _race
	return await _until_left()


## end_hiscore's View Replay: the race kept under the screen plays its recording (TrackView.view_replay)
## under the see-through screen; returns it at once, the replay panel drives it.
func view_replay() -> TrackView:
	_screen.video.reset_clip()
	_screen.video.show_layer(0, 0, 320, 200)
	_screen.set_see_through(true)
	_race.view_replay()
	_tell("replay_start", {"replay": true, "demo": false})
	return _race


## The race goes on (Continue or Re-Start Driving from the replay menu) until it is left again.
func resume_race(restart: bool) -> TrackView:
	_screen.set_see_through(false)
	_race.resume_drive(restart)
	if restart:
		_tell("race_restart", {"replay": false, "demo": false})
	else:
		_tell("race_resume", {"replay": false, "demo": false, "ticks": _race.race.state.game_frame})
	return await _until_left()


## _race into the window: in a split screen (SplitView) when a plugin draws one (ViewRegistry.split)
## and drives the opponent's car (SimRegistry.drive_opponent) of a race `with_human` (the opponent
## menu's second player), else alone.
func _add_race(with_human: bool) -> void:
	_split = null
	if with_human and views.split_layout() != "" and plugins != null and plugins.sim.drives_opponent():
		_split = SplitView.new(_race, views.split_layout(), views.split.get("keys", {}))
		add_child(_split)
	else:
		add_child(_race)


## The node _race went into the window as (its SplitView, else itself).
func _race_node() -> Node:
	return _split if _split != null and is_instance_valid(_split) else _race


## A race gets the plugins' tables; a plugin's menu song stops, as begin_race stops the card's.
func _give_tables(race: TrackView) -> void:
	race.views = views
	race.plugins = plugins
	race.sounds = sounds
	sounds.stop_song()


func _until_left() -> TrackView:
	_show_menus(false)
	await _race.left_race
	if not _race.buffer_full:
		_tell_end()
	_after_left()
	return _race


func _after_left() -> void:
	_race.set_process_unhandled_input(false)
	_screen.video.reset_clip()
	_screen.video.show_layer(0, 0, 320, 200)
	_screen.set_see_through(true)
	_show_menus(true)


## The race's picture covered (the screen opaque again) once the evaluation's first picture is up; the
## race itself stays for View Replay until free_race.
func cover_race() -> void:
	_screen.set_see_through(false)


## The race taken away.
func free_race() -> void:
	if _race != null:
		backlights = 0x2E  # update_frame's last setting while the cars were drawn (2Fh when braking)
		if _race.race != null:
			cameramode = _race.race.camera.mode
		_race_node().queue_free()
		_race = null
		_split = null
	_screen.set_see_through(false)
