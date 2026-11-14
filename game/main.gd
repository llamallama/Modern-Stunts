class_name Game
extends Node
## The program: the menus (Menus on a MenuScreen) and, between them, a race (TrackView). Launched
## with any flag besides --data-dir and --window it goes straight to TrackView with those flags,
## as the debug tools and the flags that choose a car, opponent or track need.

const TRACK_VIEW := preload("res://track_view.tscn")
## Flags that still show the menus (menu-script and out: debug, MenuScript).
const MENU_FLAGS := ["data-dir", "window", "menu-script", "out"]

var _screen: MenuScreen
var _race: TrackView
## The program's sound (audio_load_driver at the start, as main does): the menus' songs and every
## race's sounds, so the music and sound effect switches last; null without the native library.
var sound: SoundBackend
var _sound_player := SoundPlayer.new()


func _ready() -> void:
	var flags := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.substr(2).split("=", true, 1)
			flags[parts[0]] = parts[1] if parts.size() > 1 else true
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
	if Debug.ENABLED and flags.has("window"):
		var size: PackedStringArray = str(flags["window"]).split("x")
		if size.size() == 2:
			get_window().mode = Window.MODE_WINDOWED
			get_window().size = Vector2i(int(size[0]), int(size[1]))
	var pvs := ResFile.load_file(dir.path_join("SDMAIN.PVS"))
	_screen = MenuScreen.new()
	add_child(_screen)
	_screen.setup(dir, StuntsData._parse_palette(pvs.chunks["!pal"]))
	sound = Sound.new(dir)
	if sound.ok:
		_sound_player.build(self, sound)
	_show_menus(true)
	if Debug.ENABLED and flags.has("menu-script"):
		var script_player := MenuScript.new()
		add_child(script_player)
		script_player.setup(str(flags["menu-script"]), str(flags.get("out", "")), _screen)
	await Menus.new(_screen, self).run()
	_sound_player.stop()
	get_tree().quit()


func _show_menus(on: bool) -> void:
	_screen.visible = on
	_screen.set_process_input(on)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if on else Input.MOUSE_MODE_VISIBLE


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
	_race.from_menu = true
	_race.sound = sound
	add_child(_race)
	return await _until_left()


## The race goes on (Continue or Re-Start Driving from the replay menu) until it is left again.
func resume_race(restart: bool) -> TrackView:
	_screen.set_see_through(false)
	_race.resume_drive(restart)
	return await _until_left()


func _until_left() -> TrackView:
	_show_menus(false)
	await _race.left_race
	_race.set_process_unhandled_input(false)
	_screen.video.reset_clip()
	_screen.video.show_layer(0, 0, 320, 200)
	_screen.set_see_through(true)
	_show_menus(true)
	return _race


## The race's picture taken away (once the evaluation screen covers it).
func free_race() -> void:
	if _race != null:
		_race.queue_free()
		_race = null
	_screen.set_see_through(false)
