class_name Game
extends Node
## The program: the menus and, between them, a race (TrackView); any flag not
## in MENU_FLAGS goes straight to a race (docs/flags.md).

const TRACK_VIEW := preload("res://track_view.tscn")
const MENU_FLAGS := ["data-dir", "window", "rpl", "rpl-play", "input-script", "remote-input", "sound", "settings",
		"plugins-dir", "record", "perf-log", "rumble-fd"]
## No user settings, no plugins.
const SCRIPTED_FLAGS := ["input-script", "rpl", "rpl-play"]
## Godot's own options that make a launch scripted (captures).
const SCRIPTED_ENGINE_ARGS := ["--write-movie", "--fixed-fps"]

var _screen: MenuScreen
var _menus: Menus
var _race: TrackView
## A plugin's race container holding _race; null while the race is alone.
var _container: Control
## audio_load_driver at the start, as main does, for menus and races alike;
## null without the native library.
var sound: SoundBackend
## The original's global, kept between races: each idle demo takes the next.
var cameramode := 0
## backlights_paint_override for shapes outside a race: 0 at the start, 0x2D
## after the car menu, 0x2E after a race.
var backlights := 0
var _sound_player := SoundPlayer.new()
var settings := GameSettings.new()
## Null on the direct way to a race.
var plugins: PluginHost
## The tables plugins add to; every race gets them.
var views := ViewRegistry.new()
var sounds := SoundRegistry.new()
## "ad", "mt" or a plugin's card id.
var sound_card := "ad"
## --window gave the window, so it is not saved.
var _window_from_flag := false
## --record's file (debug): the races driven from the menus write to it.
var _record_file := ""
var _mode_before_fullscreen := Window.MODE_MAXIMIZED
var input: InputRouter
## Null in a scripted launch.
var controllers: Controllers
## Null on the direct way to a race.
var fps_counter: FpsCounter
## What race_start and the other race hooks are told.
var _race_about := {}
var _quit_told := false
## GameFiles.version at the screen's last palette, font and pointer read.
var _files_version := -1


## Shows why the game cannot start, in a message box and the log, then quits.
func _refuse_start(why: String) -> void:
	push_error(why)
	if DisplayServer.get_name() != "headless":
		OS.alert(why, "Modern Stunts")
	get_tree().quit(1)


## The Stunts 1.1 folder: the one the flag or STUNTS_DIR gives, else stunts/
## beside the game, the one kept in settings, or one the player picks.
func _stunts_dir(flags: Dictionary, scripted: bool) -> String:
	var given := flags.has("data-dir") or OS.get_environment("STUNTS_DIR") != ""
	var dir := LaunchFlags.data_dir(flags)
	var good := StuntsFolder.release(dir) == StuntsFolder.WANTED
	if not good and not given and StuntsFolder.release(settings.stunts_dir()) == StuntsFolder.WANTED:
		return settings.stunts_dir()
	var folder := StuntsFolder.new()
	while not good and not given and not scripted and StuntsFolder.can_pick():
		if not await folder.ask(dir, self):
			get_tree().quit()
			return ""
		var picked: Variant = await folder.pick()
		if picked == null:
			break
		if picked.is_empty():
			continue
		dir = picked
		good = StuntsFolder.release(dir) == StuntsFolder.WANTED
		if good:
			settings.set_stunts_dir(dir)
	if not good:
		var why := StuntsFolder.refusal(dir)
		if OS.get_name() == "macOS" and not given and not LaunchFlags.can_untranslocate():
			why += " If stunts/ is beside the game, move Modern Stunts.app out of its folder and back in Finder."
		_refuse_start(why)
		return ""
	return dir


## Godot's vsync on Wayland waits for the desktop before each frame, which
## slows weak GPUs; the cap is the fastest screen's rate, as it hides which.
func _pace_wayland() -> void:
	if DisplayServer.get_name() != "Wayland" or DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_ENABLED:
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if Engine.max_fps > 0:
		return
	for screen in DisplayServer.get_screen_count():
		Engine.max_fps = maxi(Engine.max_fps, roundi(DisplayServer.screen_get_refresh_rate(screen)))


func _ready() -> void:
	_pace_wayland()
	var flags := LaunchFlags.read()
	for name in ["input-script", "remote-input"]:
		if Debug.ENABLED and flags.has(name):
			add_child(InputScript.new(str(flags[name])))
	if Debug.ENABLED and flags.get("record") is String:
		_record_file = flags["record"]
	if Debug.ENABLED and flags.has("perf-log"):
		add_child(PerfLog.new())
	var direct := false
	for name in flags:
		if not name in MENU_FLAGS:
			direct = true
	if direct:
		add_child(HiddenPointer.new())
		add_child(TRACK_VIEW.instantiate())
		return
	var scripted := DisplayServer.get_name() == "headless"
	for name in SCRIPTED_FLAGS:
		scripted = scripted or (Debug.ENABLED and flags.has(name))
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
		if size.size() == 2 and size[0].is_valid_int() and size[1].is_valid_int() \
				and int(size[0]) > 0 and int(size[1]) > 0:
			get_window().mode = Window.MODE_WINDOWED
			get_window().size = Vector2i(int(size[0]), int(size[1]))
	else:
		_apply_window()
	var dir := await _stunts_dir(flags, scripted)
	if dir.is_empty():
		return
	GameFiles.setup(dir)
	_files_version = GameFiles.version
	var pvs := ResFile.load_file(dir.path_join("SDMAIN.PVS"))
	if pvs == null or not pvs.chunks.has("!pal"):
		_refuse_start("SDMAIN.PVS with its palette is missing from the Stunts game folder: %s" % dir)
		return
	if GameFont.load_file(dir.path_join("FONTDEF.FNT")) == null:
		_refuse_start("FONTDEF.FNT, the menu font, is missing or damaged in the Stunts game folder: %s" % dir)
		return
	# only now: the folder dialogs and these alerts need the system's pointer
	add_child(HiddenPointer.new())
	input = InputRouter.new(settings)
	add_child(input)
	if not scripted:
		controllers = Controllers.new(self, input, settings)
		input.controllers = controllers
		if flags.has("rumble-fd"):
			controllers.motor = PulseMotor.open(str(flags["rumble-fd"]))
	_screen = MenuScreen.new()
	_screen.input = input
	add_child(_screen)
	_screen.setup(dir, StuntsData.parse_palette(pvs.chunks["!pal"]))
	fps_counter = FpsCounter.new(_screen)
	add_child(fps_counter)
	fps_counter.show_counter(settings.fps_counter())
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
	if scripted:
		plugins.use_temp_data()
	if flags.get("plugins-dir") is String:
		plugins.discover(PackedStringArray([str(flags["plugins-dir"])]), true)
	elif not scripted:
		plugins.discover(PluginHost.search_dirs())
	plugins.load_enabled()
	input.host = plugins
	_sync_files()
	_show_menus(true)
	var menus := Menus.new(_screen, self)
	_menus = menus
	menus.config["music"] = music
	menus.config["sound_effects"] = effects
	var saved_card := settings.sound_backend()
	if not flags.has("sound") and not saved_card in GameSettings.CARDS and sounds.available(saved_card):
		switch_card(saved_card, music, effects)  # a plugin's card, made once plugins load
	await plugins.menus_ready(menus)
	_sync_files()
	_plugin_buttons(menus)
	if Debug.ENABLED and flags.has("rpl"):
		var replay := ReplayFile.load_file(str(flags["rpl"]))
		if replay != null and not await menus.replay_refused(replay):
			menus.replay_play_at_once = flags.has("rpl-play")
			await menus.play_replay(replay)
			await menus.play_pending()
	await menus.run()
	_sound_player.stop()
	_remember_window()
	_tell_quit()
	get_tree().quit()


## InputRouter updates first.
func _process(_delta: float) -> void:
	if input != null and input.just_pressed("window_fullscreen"):
		toggle_fullscreen()


## Shown or hidden now and kept in settings.cfg.
func set_fps_counter(on: bool) -> void:
	settings.set_fps_counter(on)
	if fps_counter != null:
		fps_counter.show_counter(on)


func is_fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]


## Back to the window it left; saved at the end as any window is.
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


func data_dir() -> String:
	return _screen.data_dir if _screen != null else ""


## The menu screen's raw 320x200 frame (debug captures); null without a screen.
func menu_frame() -> Image:
	return _screen.raw_frame() if _screen != null else null


## What waits for input now: "race", the menu screen (Menus.running_screen)
## that polled input this frame with its picture drawn, else "".
func waiting_screen() -> String:
	if _race != null and _race.takes_escape():
		return "race"
	if _menus == null or _screen.dissolving or _screen.polled_frame != Engine.get_process_frames():
		return ""
	return _menus.running_screen


## SDMAIN.PVS "!pal", a plugin's once its game files are there.
func palette() -> PackedColorArray:
	_sync_files()
	return _screen.palette if _screen != null else PackedColorArray()


## Rereads palette, font and pointer when GameFiles changed; an unreadable
## palette keeps the one before.
func _sync_files() -> void:
	if _screen == null or _files_version == GameFiles.version:
		return
	_files_version = GameFiles.version
	var pvs := ResFile.load_file(_screen.data_dir.path_join("SDMAIN.PVS"))
	var pal := StuntsData.parse_palette(pvs.chunks["!pal"]) if pvs != null and pvs.chunks.has("!pal") else _screen.palette
	_screen.reload_files(pal)


## After PluginHost.switch: files reread, buttons updated, and a picked car that
## is gone back to COUN.
func plugins_changed() -> void:
	_sync_files()
	if _has_race():
		_race.prepare_rewinds()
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


## Plugins above Exit to DOS while the Plugins page lists any plugin; Extras
## before it while Menus.extras or options_overflow has an entry.
func _plugin_buttons(menus: Menus) -> void:
	var at := menus.options_buttons.find_custom(func(b: Dictionary) -> bool: return b.get("id", "") == "plugins" and not b.has("run"))
	var listed := not plugins.listed().is_empty() and menus.screens.has("plugins")
	if listed and at < 0:
		menus.add_option({"id": "plugins"}, "dos")
	elif not listed and at >= 0:
		menus.options_buttons.remove_at(at)
	var extras := menus.options_buttons.find_custom(func(b: Dictionary) -> bool: return b.get("id", "") == "extras" and b.get("core", false))
	var want := not menus.extras_entries().is_empty() and menus.screens.has("extras")
	if want and extras < 0:
		menus.add_option({"id": "extras", "core": true, "label": "Extras", "run": func(_menu: OptionsMenu) -> Variant: return await menus.open("extras", menus.config)}, "plugins")
	elif not want and extras >= 0:
		menus.options_buttons.remove_at(extras)


## Driven, under its replay panel or kept for View Replay: race plugins do not
## switch then (PluginHost.switch_problem).
func in_race() -> bool:
	return _race != null and is_instance_valid(_race)


## Once. A race still there stops first, so no tick calls a plugin let go.
func _tell_quit() -> void:
	NextFrame.quitting = true
	if controllers != null and not _quit_told:
		controllers.quit()
	if plugins != null and not _quit_told:
		_quit_told = true
		plugins.call_hook("game_quit")
		if in_race():
			_race.process_mode = Node.PROCESS_MODE_DISABLED
			free_race()
		plugins.shutdown()


func _tell(hook: String, extra := {}) -> void:
	if controllers != null:
		controllers.race_event(hook)
	if plugins == null:
		return
	var about := _race_about.duplicate()
	about.merge(extra, true)
	about.make_read_only()
	plugins.call_hook(hook, [about])


## The race being driven or replayed, else null.
func current_race() -> Race:
	return _race.race if in_race() else null


## The drive held `ticks` back (TrackView.rewind_by); -1 without a drive.
func rewind_by(ticks: int) -> int:
	return _race.rewind_by(ticks) if _has_race() else -1


## The drive going on after rewind_by; false when no rewind holds it.
func drive_on() -> bool:
	return _has_race() and _race.drive_on()


func _has_race() -> bool:
	return _race != null and is_instance_valid(_race) and _race.race != null


## RaceState.end_kind as it happens (1 crash, 2 water, 3 finish, 4 other end;
## 0 none); race_end comes only once the drive is over.
func race_end_kind() -> int:
	if _race == null or not is_instance_valid(_race) or _race.race == null:
		return 0
	return _race.race.state.end_kind


func _tell_end() -> void:
	var state: RaceState = _race.race.state if _race.race != null else null
	var kind := state.end_kind if state != null else 0
	# a drive's end, or the demo's: the one replay that has a race_end
	_tell("race_end", {"replay": _race.demo, "demo": _race.demo, "end_kind": kind, "finished": kind == 3, "ticks": state.game_frame if state != null else 0})


## Maximized is how the project starts, so it needs nothing.
func _apply_window() -> void:
	match settings.window_mode():
		"fullscreen":
			get_window().mode = Window.MODE_FULLSCREEN
		"windowed":
			get_window().mode = Window.MODE_WINDOWED
			var size := settings.window_size()
			if size.x > 0 and size.y > 0:
				get_window().size = size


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


## DEVIATION: the original picks the card only at launch (/s). Falls back to
## the AdLib when `card` fails.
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
	sounds.card_switched()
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


## Driven or under the see-through replay panel: the post-process passes' scope.
func _race_on_screen() -> bool:
	return _race != null and (not _screen.visible or _screen.is_see_through())


func _track_file(config: Dictionary) -> String:
	var path := Menus.track_file(_screen.data_dir, config)
	return path if path != "" else _screen.data_dir.path_join(str(config["track"]) + ".TRK")


## A fresh race view, fed by the menus' sound and input.
func _new_race() -> void:
	free_race()
	_race = TRACK_VIEW.instantiate()
	_race.from_menu = true
	_race.sound = sound
	_race.router = input


## The launch flags that pick a race's cars (the opponent's only with one).
func _race_flags(car: Variant, paint: Variant, transmission: Variant, opponent: int, opp_car: Variant, opp_paint: Variant, opp_transmission: Variant, human: bool) -> Dictionary:
	var flags := {
		"data-dir": _screen.data_dir,
		"car": car,
		"paint": str(paint),
		"transmission": str(transmission),
	}
	if opponent != 0:
		flags["opponent"] = str(opponent)
		flags["opp-car"] = opp_car
		flags["opp-paint"] = str(opp_paint)
		flags["opp-transmission"] = str(opp_transmission)
		if human:
			flags["human-opponent"] = "1"  # the opponent menu's second player
	return flags


## run_game: the race stays frozen under the see-through menus, as the
## original's screen still shows it, until free_race.
func run_game(config: Dictionary) -> TrackView:
	_new_race()
	_race.launch_flags = _race_flags(config["car"], config["paint"], config["transmission"], int(config["opponent"]), config.get("opp_car"), config.get("opp_paint"), config["opp_transmission"], bool(config.get("human_opponent", false)))
	_race.launch_flags["track"] = _track_file(config)
	if _record_file != "":
		_race.launch_flags["record"] = _record_file
	if config.get("track_data") is Track:
		_race.track_data = config["track_data"]
	_give_tables(_race)
	var opponent := int(config["opponent"])
	_race_about = {
		"track": str(config["track"]), "track_file": "" if config.get("track_data") is Track else _track_file(config),
		"car": str(config["car"]), "opponent": opponent, "opponent_car": str(config["opp_car"]) if opponent != 0 else "",
		"replay": false, "demo": false,
	}
	_add_race()
	_tell("race_start")
	return await _until_left()


## run_game with game_recordedframes not 0: returns at once; the replay panel
## drives it, and it stops at its end.
func run_replay(replay: ReplayFile, carry := {}) -> TrackView:
	_new_replay_race(replay)
	_race.replay_carry = carry
	_add_race()
	_tell("replay_start")
	_race.set_process_unhandled_input(false)
	_screen.video.reset_clip()
	_screen.video.show_layer(0, 0, 320, 200)
	_screen.set_see_through(true)
	_show_menus(true)
	return _race


## run_game with idle_expired: the demo until a key, a mouse button or its end.
func run_demo(replay: ReplayFile, camera_mode: int) -> TrackView:
	_new_replay_race(replay)
	_race.demo = true
	_race.demo_camera = camera_mode
	_race_about["demo"] = true
	_add_race()
	_tell("replay_start")
	return await _until_left()


func _new_replay_race(replay: ReplayFile) -> void:
	_new_race()
	_race.replay = replay
	_race.launch_flags = _race_flags(replay.player_car, replay.player_paint, replay.player_transmission, replay.opponent, replay.opponent_car, replay.opponent_paint, replay.opponent_transmission, replay.human_opponent)
	_give_tables(_race)
	_race_about = {
		"track": replay.track_name, "track_file": "", "car": replay.player_car, "opponent": replay.opponent,
		"opponent_car": replay.opponent_car_or_none(), "replay": true, "demo": false,
	}


## Load REPLAY (loc_2450A): a new race in place of the one shown, the globals
## kept (TrackView.replay_carry), stopped at its first tick.
func load_replay(replay: ReplayFile) -> TrackView:
	var carry := _race.replay_globals()
	# at once, so the new race's camera is the only one
	var shown := _race_node()
	remove_child(shown)
	shown.queue_free()
	_race = null
	_container = null
	return run_replay(replay, carry)


## The answer to "rbf" (replay buffer full): drive on, or end for the panel.
func answer_buffer_full(stop: bool) -> TrackView:
	_screen.set_see_through(false)
	_show_menus(false)
	_race.answer_buffer_full(stop)
	if stop:
		_tell_end()
		_after_left()
		return _race
	return await _until_left()


## end_hiscore's View Replay: the kept race plays its recording; the replay
## panel drives it.
func view_replay() -> TrackView:
	_screen.video.reset_clip()
	_screen.video.show_layer(0, 0, 320, 200)
	_race.set_drawn(true)
	_screen.set_see_through(true)
	_race.view_replay()
	_tell("replay_start", {"replay": true, "demo": false})
	return _race


## Continue or Re-Start Driving from the replay menu.
func resume_race(restart: bool) -> TrackView:
	_screen.set_see_through(false)
	_race.resume_drive(restart)
	if restart:
		_tell("race_restart", {"replay": false, "demo": false})
	else:
		_tell("race_resume", {"replay": false, "demo": false, "ticks": _race.race.state.game_frame})
	return await _until_left()


## In a plugin's race container when it gives one, else alone.
func _add_race() -> void:
	_container = views.contain_race(_race)
	add_child(_container if _container != null else _race)


func _race_node() -> Node:
	return _container if _container != null and is_instance_valid(_container) else _race


## A plugin's menu song stops, as begin_race stops the card's.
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


## Once the evaluation's first picture is up; the race stays for View Replay,
## not drawn while the screen covers it.
func cover_race() -> void:
	_screen.set_see_through(false)
	if _race != null:
		_race.set_drawn(false)


func free_race() -> void:
	if _race != null:
		backlights = 0x2E  # update_frame's last setting (2Fh when braking)
		if _race.race != null:
			cameramode = _race.race.camera.mode
		_race_node().queue_free()
		_race = null
		_container = null
	_screen.set_see_through(false)
