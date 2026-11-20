class_name Menus
extends RefCounted
## The original's way from the title to a race and back (ported_stuntsmain_, run_intro_looped,
## run_intro, run_menu in asmorig/seg000.asm). `game` runs the race (run_game) between menus.
## Left alone for a while (idle_counter; run_menu, the track menu, the car menu) the menus play the
## idle demo (`demo`).

## run_menu's buttons (dseg menu_buttons_x1 ...): 0 drive, 1 car, 2 opponent, 3 track, 4 options.
const BUTTONS_X1 := [105, 66, 5, 190, 255]
const BUTTONS_X2 := [208, 107, 67, 253, 312]
const BUTTONS_Y1 := [119, 77, 114, 76, 116]
const BUTTONS_Y2 := [197, 120, 170, 122, 166]
## The button left and right of each (dseg 280h and 286h).
const BUTTON_LEFT := [1, 2, 4, 0, 3]
const BUTTON_RIGHT := [3, 0, 1, 4, 2]
## mouse_timer_sprite_unk's two colours of the picked button's frame (word_407CE, word_407D0).
const FRAME_COLOUR_A := 5
const FRAME_COLOUR_B := 14
## run_menu's idle time-out in ticks (idle_counter > 1770h).
const IDLE_TICKS := 6000

var screen: MenuScreen
var game: Game
## MAIN.RES: the dialogs' texts; read again when the game files changed since (a plugin's layer
## switched on or off live, GameFiles.version), so the menus show what a launch would read.
var main_res: ResFile:
	get:
		if _main_res_version != GameFiles.version:
			_main_res_version = GameFiles.version
			_main_res = ResFile.load_file(screen.data_dir.path_join("MAIN.RES"))
		return _main_res
var _main_res: ResFile
var _main_res_version := -1
## gameconfig as set_default_car sets it.
## Plain data, so a screen (or a plugin's) reads and writes it without knowing the others; opp_car ""
## is game_opponentcarid 0xFF (none chosen).
## track_dir is the file dialog's path (the buffer at 9Ch): "" for the game folder; track_file the
## file the track was read from (td14 stays in memory while the path is edited; "" the game folder's). music and
## sound_effects are audioflag2 and audioflag6 (1 on), for the sound to read. replay_dir and
## replay_name are the replay dialogs' path and name (byte_3B85E and the buffer at 140h); track_data a
## replay's track (take_replay) or the track editor's. human_opponent (not in the original): the
## opponent menu's second player (SimRegistry.drive_opponent) picked, opponent then its stand-in driver.
var config := {"car": "COUN", "paint": 0, "transmission": 1, "opponent": 0, "human_opponent": false, "opp_car": "", "opp_paint": 0, "opp_transmission": 0, "track": "DEFAULT", "track_dir": "", "track_file": "", "music": 1, "sound_effects": 1, "replay_dir": "", "replay_name": ""}
## The screens the main menu and the other screens open, by id: each entry makes an object with
## `run(config)` (a coroutine). A plugin can replace or wrap an entry without touching the rest; a
## replacement keeps the entry's signature and return value as noted on it. The main menu's car,
## opponent, track and options: what run returns is a ReplayFile to play (the Options menu's Load
## Replay) or anything else for the main menu again.
var screens := {
	"car": func() -> Object: return CarMenu.new(self),
	"opponent": func() -> Object: return OpponentMenu.new(self),
	"opponent_car": func() -> Object: return CarMenu.new(self, int(config["opponent"]), human_entry() if bool(config["human_opponent"]) else {}),
	# run(config, entry := 0): entry 1 opens the editor first (a track track_setup rejects, _do_game1)
	"track": func() -> Object: return TrackMenu.new(self),
	"options": func() -> Object: return OptionsMenu.new(self),
	# after Esc in a race (menus.race_view); run returns "continue", "restart" or "main_menu"
	"replay": func() -> Object: return ReplayPanel.new(self),
	# after a race (menus.race_view); run returns 1 to drive again, else the main menu
	"evaluation": func() -> Object: return EvalScreen.new(self),
	# the track menu's New/Edit Tracks; leaves the track in config["track_data"]
	"track_editor": func() -> Object: return TrackEditor.new(self),
	# after the title pictures (run_intro_looped): the 3D intro and the credits; run returns 1 after a key;
	# free_nodes(), when the object has it, is called once the intro's last picture is gone
	"intro": func() -> Object: return Intro.new(self),
	# the Options menu's Controls pages (not in the original's form: ControlsMenu)
	"controls": func() -> Object: return ControlsMenu.new(self),
	# the Options menu's Graphics page, Fullscreen on / off (not the original's graphic levels: GraphicsMenu)
	"graphics": func() -> Object: return GraphicsMenu.new(self),
	# the Options menu's Plugins button (not in the original; PluginHost)
	"plugins": func() -> Object: return PluginsPage.new(self),
	# the Options menu's Extras button, shown when extras_entries has one (not in the original)
	"extras": func() -> Object: return ExtrasMenu.new(self),
	# a plugin's settings from the Plugins page; the object's `plugin` (PluginInfo) is set before run
	"plugin_settings": func() -> Object: return PluginSettings.new(self),
}
## The Extras menu's entries (ExtrasMenu; not in the original), which plugins add to: as a plugin's
## Options button, {"id", "label": String or Callable() -> String, "greyed" (optional), "run":
## Callable(menu: ExtrasMenu, config: Dictionary)}; run is awaited, and what it returns other than
## null is what the Options menu returns (a ReplayFile is played). Game adds the Extras button to the
## Options menu, before Plugins, when this or options_overflow has any entry after menus_ready and
## each live switch. add_extra puts one in; the menu shows extras_entries.
var extras: Array[Dictionary] = []
## The Controls page's entries after Rumble and Lights (ControlsMenu; not in the original), which
## plugins add to: {"id", "label": String or Callable() -> String, "greyed": bool or Callable() -> bool
## (optional), "run": Callable(menu: ControlsMenu, config: Dictionary), "player" (optional: 1 or 2, a
## setting of that player's, shown on their page after the groups instead)}; run is awaited, then the
## page shows again, unless it returned something (the Options menu then returns that). One without a
## run is greyed (a line of text). ControlsMenu.edit shows a plugin's binding source as the players'
## pages are. add_control puts one in. The game's own "player_1" entry (Keys and buttons, or Player 1
## controls with a player 2: PlayerBindings) is there from the start, so a plugin puts its settings
## before it and its binding pages after it.
var controls: Array[Dictionary] = []
## The in-race Display Options' plugin entries (ReplayPanel; not in the original), buttons after
## GAME.PRE "mdo"'s own, in order: {"id", "label": String or Callable() -> String, "greyed" (optional:
## bool or Callable() -> bool), "run": Callable(panel: ReplayPanel, config: Dictionary), "stay"
## (optional bool)}; run is awaited once the dialog has closed, then the race is drawn again, and with
## stay the dialog shows again on that entry (labels and greying read anew). The label is shown without dialog
## control characters and cut to fit (PluginsPage.fit); one without a run Callable is greyed. With
## none the dialog is the original's. add_display_option puts one in.
var display_options: Array[Dictionary] = []
## The main menu's picture (run_menu's SDMSEL "scrn"): null for that, else a Callable() ->
## StuntsSprite that a plugin sets (StuntsPlugin.load_sprite) to draw its own, buttons and all.
var main_picture: Variant = null
## run_menu's hit areas, one per menu_buttons entry in its order: x1, x2, y1, y2 (inclusive, the
## original's 320x200 pixels), left and right (the area Left and Right go to); the frame blinks
## round the one picked. A plugin with its own picture may move them or add one (with its screen id
## appended to menu_buttons, and left / right of its neighbours changed to reach it); a left or
## right outside the list stays put, and an empty list is the original's.
var main_areas: Array[Dictionary] = []
## The main menu's buttons in run_menu's order (0 drive, 1 car, 2 opponent, 3 track, 4 options);
## "" for a button with no screen yet.
var menu_buttons := ["", "car", "opponent", "track", "options"]
## The Options menu's buttons in order (OptionsMenu). The original's are MISC "mop"'s buttons by
## their index ("mop"; Graphics moved up under Controls), Controls ("label" in place of mop's
## "Driving input device") opening the Controls pages (ControlsMenu, screen "controls"; a
## deviation) and Graphics ("label" in place of mop's "Set graphic level") opening the Graphics page
## (GraphicsMenu, screen "graphics"; a deviation); "card" is the sound card button
## (a deviation) and "plugins" the Plugins button, which Game adds last when any plugin is found.
## A plugin's: {"id": String, "label": String or Callable() -> String, "greyed": bool or
## Callable() -> bool (optional), "run": Callable(menu: OptionsMenu, config: Dictionary)}; run is
## awaited, then the menu shows again, unless it returned something: the menu then returns that
## (a ReplayFile is played). The label is shown without dialog control characters and cut to fit
## (PluginsPage.fit); one without a run Callable is greyed. add_option puts one in. Only the first
## OPTIONS_CAP plugin buttons show there (options_shown); the rest are the Extras menu's first
## entries (extras_entries), worked out each time either menu is drawn.
var options_buttons: Array[Dictionary] = [
	{"id": "controls", "mop": 0, "label": "Controls"},
	{"id": "graphics", "mop": 4, "label": "Graphics"},
	{"id": "music", "mop": 1},
	{"id": "sound", "mop": 2},
	{"id": "card"},
	{"id": "replay", "mop": 3},
	{"id": "dos", "mop": 5},
	{"id": "done", "mop": 6},
]
## The plugin buttons the Options menu shows (plugin_option), in options_buttons' order; those past
## it go to the Extras menu, whose button Game then adds. The original's box (MISC "mop": "Options",
## its gap and 7 buttons, 14 + 7 * 10 pixels of text with FONTDEF's 8-pixel lines plus 2) with the
## sound card's line is 94 high, so show_dialog centres it at y = (200 - 94) / 2 = 53 and the box
## runs from 45, below the title and version (gstu, gver at rows 6 and 16), to y + h + 8. The box
## keeps that top with more buttons (OptionsMenu._top); Extras and Plugins make h 114, and each
## plugin button 10 more: 53 + 114 + 10n + 8 <= 200 for n <= 2. So the box never leaves the screen
## nor moves, and it is at most the original's with four more lines.
const OPTIONS_CAP := 2
## show_waiting's y (waitflag).
var waitflag := 0xB4
var idle_counter := 0
## idle_expired: the menus' time-out has run out; run_menu then picks Drive, which plays the demo.
var idle_expired := 0
## Set by exit_to_dos: run() returns and the program ends.
var quitting := false
## The last file_load_audiores's song, voices and part, which a sound card switch starts again.
var song := PackedStringArray()
## The race just over (its last picture still shown), for the evaluation screen.
var race_view: TrackView
## end_hiscore's last picks of the opponent's texts (word_40D40, end_hiscore_random, word_40D44).
var eval_picks := [0, 0, 0]
## byte_459E0: the last name given for a high score.
var last_name := ""
## byte_3E9DB: the replay panel's focused button (the menu button at first).
var replay_focus := 6
## --rpl-play (debug): the replay panel starts by playing from the start.
var replay_play_at_once := false
## mouse_timer_sprite_unk's state (word_45D1C, word_45D06).
var _blink_time := 0
var _blink_colour := 0


func _init(menu_screen: MenuScreen, owner: Game) -> void:
	screen = menu_screen
	game = owner
	controls.append({"id": "player_1", "label": func() -> String: return PlayerBindings.page_title(game.input),
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			await menu.edit(PlayerBindings.new(game.input, game.controllers))
			return null})
	for i in BUTTONS_X1.size():
		main_areas.append({"x1": BUTTONS_X1[i], "x2": BUTTONS_X2[i], "y1": BUTTONS_Y1[i], "y2": BUTTONS_Y2[i], "left": BUTTON_LEFT[i], "right": BUTTON_RIGHT[i]})


## locate_text_res: text resource "e" + id of `res`.
static func text(res: ResFile, id: String) -> String:
	var bytes: PackedByteArray = res.chunks.get("e" + id, PackedByteArray())
	return bytes.get_string_from_ascii()


## ported_stuntsmain_'s loop from _do_intro on. Returns when the player quits.
func run() -> void:
	var state := "intro"
	while true:
		match state:
			"intro":
				idle_expired = 0  # loc_1042D
				var key := await run_intro_looped()
				state = "ask_dos" if key == MenuScreen.KEY_ESC_CODE else "menu"
			"ask_dos":
				var r := await Dialog.show(screen, 2, true, text(main_res, "dos"), -1, -1, Dialog.BORDER_COLOUR, [], 0)
				if r >= 1:
					return
				state = "intro"
			"menu":
				if not is_audioloaded():
					file_load_audiores("skidslct", "skidms", "SLCT")
				var pick := await run_menu()
				match pick:
					-1:
						await audio_unload()  # _prepare_intro
						state = "intro"
					0:
						if idle_expired != 0:
							await demo()  # then _do_intro0 (or _prepare_intro without the editor)
							state = "intro"
						elif await track_refused(config_track()):
							pass  # not in the original: a track needing plugin pieces that are not here is not raced or edited
						elif _track_setup_error() != 0 and screens.has("track"):
							# _do_game1: a track track_setup rejects goes to run_tracks_menu(1), the
							# editor first, then the track menu, then the main menu
							await screens["track"].call().run(config, 1)
						else:
							await drive()
					_:
						await screen.check_input()
						var id: String = menu_buttons[pick] if pick < menu_buttons.size() else ""
						if screens.has(id):
							show_waiting()
							await screen.frame()
							var result: Variant = await open(id, config)
							if quitting:
								return
							if result is ReplayFile:
								await play_replay(result)  # run_option_menu's Load Replay


## file_load_audiores: the song `song_file` with the voices `voice` from its part `part`, e.g. "skidtitl",
## "skidms", "TITL" (the game's sound: Game.sound; none without it).
func file_load_audiores(song_file: String, voice: String, part: String) -> void:
	song = PackedStringArray([song_file, voice, part])
	game.sounds.play_song(song)  # the card's (Game.sound), or a plugin's (the menu_song hook)


## audio_unload: the song stops, fading out first (the original waits on its timer meanwhile).
func audio_unload() -> void:
	song = PackedStringArray()
	game.sounds.stop_song()
	if game.sound == null:
		return
	game.sound.stop_song()
	# the fade is about 1.5 seconds of the sound's own timer; should nothing move that timer on (no
	# audio output), the rest passes at once after 3 seconds of frames
	var waited := 0.0
	while game.sound.busy():
		if waited > 3.0:
			game.sound.finish_waits()
			break
		await screen.frame()
		waited += screen.get_process_delta_time()


## is_audioloaded.
func is_audioloaded() -> bool:
	return (game.sound != null and game.sound.song_loaded()) or game.sounds.song_playing()


## call_exitlist2: the program ends once the screen running returns.
func exit_to_dos() -> void:
	quitting = true


## Puts `entry` into options_buttons before the button with id `before` (at the end without one).
func add_option(entry: Dictionary, before := "") -> void:
	for i in options_buttons.size():
		if before != "" and options_buttons[i]["id"] == before:
			options_buttons.insert(i, entry)
			return
	options_buttons.append(entry)


## A plugin's button of options_buttons: not mop's, the sound card's, Plugins (without a run) or
## Game's Extras ("core").
static func plugin_option(button: Dictionary) -> bool:
	var id: Variant = button.get("id", "")
	return not (button.has("mop") or button.get("core", false) or id == "card" or (id == "plugins" and not button.has("run")))


## The Options menu's buttons: options_buttons without the plugin buttons past OPTIONS_CAP, and
## Plugins (Game's) just above Done wherever plugins put theirs.
func options_shown() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var plugins_button := {}
	var plugin := 0
	for button in options_buttons:
		if button.get("id", "") == "plugins" and not button.has("run"):
			plugins_button = button
			continue
		if plugin_option(button):
			plugin += 1
			if plugin > OPTIONS_CAP:
				continue
		out.append(button)
	if not plugins_button.is_empty():
		var done := out.find_custom(func(b: Dictionary) -> bool: return b.get("id", "") == "done")
		out.insert(done if done >= 0 else out.size(), plugins_button)
	return out


## The plugin buttons past OPTIONS_CAP, in options_buttons' order.
func options_overflow() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for button in options_buttons:
		if plugin_option(button):
			out.append(button)
	return out.slice(OPTIONS_CAP)


## The Extras menu's entries: options_overflow's buttons first, each as an entry with its label and
## greying ("option" the button itself) that awaits its run with an OptionsMenu (what it would get
## on the Options menu), then extras. Made anew each time: a plugin switched off takes its buttons with it.
func extras_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for button in options_overflow():
		var entry := {"id": button.get("id", ""), "label": button.get("label", ""), "greyed": button.get("greyed", false), "option": button}
		if button.get("run") is Callable:
			var run: Callable = button["run"]
			entry["run"] = func(_menu: Object, cfg: Dictionary) -> Variant: return await run.call(OptionsMenu.new(self), cfg)
		out.append(entry)
	out.append_array(extras)
	return out


## Puts `entry` into display_options before the entry with id `before` (at the end without one).
func add_display_option(entry: Dictionary, before := "") -> void:
	for i in display_options.size():
		if before != "" and display_options[i]["id"] == before:
			display_options.insert(i, entry)
			return
	display_options.append(entry)


## Puts `entry` into extras before the entry with id `before` (at the end without one).
func add_extra(entry: Dictionary, before := "") -> void:
	for i in extras.size():
		if before != "" and extras[i]["id"] == before:
			extras.insert(i, entry)
			return
	extras.append(entry)


## Puts `entry` into controls before the entry with id `before` (at the end without one).
func add_control(entry: Dictionary, before := "") -> void:
	for i in controls.size():
		if before != "" and controls[i]["id"] == before:
			controls.insert(i, entry)
			return
	controls.append(entry)


## Field `key` (run, label or greyed) of plugin entry `entry` (of options_buttons, extras, controls
## or display_options, or an extras_entries one standing for an Options button) called with `args`
## as its plugin's code (PluginHost.acting, MenuChanges.owner_of), so what it registers is that
## plugin's; a core entry's as it is.
func entry_call(entry: Dictionary, key: String, args := []) -> Variant:
	var owner := _entry_owner(entry, key)
	if owner.is_empty():
		return (entry[key] as Callable).callv(args)
	var was := PluginHost.acting
	PluginHost.acting = owner
	var out: Variant = (entry[key] as Callable).callv(args)
	PluginHost.acting = was
	return out


## entry_call's, `key`'s callable awaited (an entry's run).
func entry_run(entry: Dictionary, key: String, args := []) -> Variant:
	var owner := _entry_owner(entry, key)
	if owner.is_empty():
		return await (entry[key] as Callable).callv(args)
	var was := PluginHost.acting
	PluginHost.acting = owner
	var out: Variant = await (entry[key] as Callable).callv(args)
	PluginHost.acting = was
	return out


func _entry_owner(entry: Dictionary, key: String) -> String:
	var host: PluginHost = game.plugins if game != null else null
	if host == null:
		return ""
	return host.menu_changes.owner_of(entry.get("option", entry), key)


## Runs screen `id` from `screens` on `cfg`; returns what its run returns.
## The opponent menu's second player (SimRegistry.opponent_entry: a plugin drives the opponent's car),
## {} without.
func human_entry() -> Dictionary:
	if game == null or game.plugins == null:
		return {}
	return game.plugins.sim.opponent_entry()


func open(id: String, cfg: Dictionary) -> Variant:
	return await screens[id].call().run(cfg)


## stuntsmain from _do_game1: the race (run_game), the opponent's time when it was still racing
## (OpponentTime), then the evaluation screen (end_hiscore) until it says the main menu; its Drive
## starts the race again. The race's last picture stays under the screens until the evaluation's
## first picture covers it.
func drive() -> void:
	await _drive_with(config)


## The races of stuntsmain's loop with `cfg` (gameconfig), the first already running when `first` is
## given (a replay loaded from the options).
func _drive_with(cfg: Dictionary, first: TrackView = null) -> void:
	while true:
		if first != null:
			race_view = first
			first = null
		else:
			await audio_unload()  # _init_replay
			show_waiting()
			await screen.frame()
			race_view = await game.run_game(cfg)
		var end := await _until_race_ends(cfg)
		var choice: Variant = 2
		while true:
			if end == "main_menu":
				# byte_43966 0: no evaluation; the race's picture stays until the main menu covers it
				race_view = null
				waitflag = 0x64
				await screen.check_input()
				return
			if end == "ended":
				# run_game's end for a race that ended by itself (game_replay_mode 0)
				await OpponentTime.run(screen, screen.data_dir, race_view)
				waitflag = 0x64
				await screen.check_input()
			choice = 2
			if screens.has("evaluation"):
				choice = await open("evaluation", cfg)
			if choice != 0:
				break
			# View Replay (byte_43966 4): run_game again in replay mode, until its menu goes back to the
			# evaluation, drives on or goes to the main menu
			show_waiting()
			await screen.frame()
			race_view = game.view_replay()
			end = await _until_race_ends(cfg)
		game.free_race()
		race_view = null
		if choice != 1:
			return


## run_game's loop for the race shown: the "rbf" question and the replay panel (after Esc, or a replay
## playing) until the race ends by itself ("ended"), the panel's menu goes to the main menu ("main_menu")
## or back to the evaluation ("evaluation"); its Re-Start and Continue Driving drive on.
func _until_race_ends(cfg: Dictionary) -> String:
	while true:
		if race_view.buffer_full:
			# run_game at byte_46467: GAME.PRE "rbf" as a kind 2 dialog; any answer but the first ends the drive
			var r := await Dialog.show(screen, 2, true, text(ResFile.load_file(screen.data_dir.path_join("GAME.PRE")), "rbf"), -1, -1, Dialog.BORDER_COLOUR, [], 0)
			race_view = await game.answer_buffer_full(r > 0)
			continue
		if not race_view.escaped:
			return "ended"
		var action: Variant = await open("replay", cfg) if screens.has("replay") else "main_menu"
		if action == "main_menu" or action == "evaluation":
			race_view.leave_replay()
			race_view.escaped = false
			return action
		race_view = await game.resume_race(action == "restart")
	return "ended"


## stuntsmain after run_option_menu's Load Replay (var_A 1): gameconfig is the replay's (its cars and
## track, kept in gameconfigcopy and td20 to be put back after), track_setup, run_game in replay mode
## (no evaluation after it, byte_43966 0, unless the drive is started again from its menu).
func play_replay(replay: ReplayFile) -> void:
	await audio_unload()
	var cfg := config.duplicate()
	take_replay(cfg, replay)
	var view := game.run_replay(replay)
	view.escaped = true
	await _drive_with(cfg, view)


## A replay made with sim or track plugins that are not running at its versions, or without one
## that is running (ReplayFile's sidecar, plugin_problem): a dialog in the original's look says
## which, until a key; true then (the replay is not loaded). False for a replay that plays.
func replay_refused(replay: ReplayFile) -> bool:
	var problem := replay.plugin_problem(game.plugins if game != null else null)
	if problem.is_empty():
		return false
	var text := "This replay does not match]the plugins running:]}"
	for line in problem.split("\n"):
		text += line.left(38) + "]"
	await Dialog.show(screen, 1, true, text, -1, -1, Dialog.BORDER_COLOUR)  # each line ends with "]": Dialog draws a line only then
	return true


## A track whose .TRX sidecar names plugins not running at its versions, or pieces they do not have,
## or cannot be read (TrackRegistry.problem): a dialog in the original's look says which, until a
## key; true then (the track is not taken, raced or edited: Select Track, Drive, the editor's entry
## and Load). False for a track without a sidecar or one that loads.
func track_refused(track: Track) -> bool:
	if track == null or (track.pieces.is_empty() and track.sidecar_problem.is_empty()):
		return false
	var problem := TrackRegistry.problem(game.plugins if game != null else null, track)
	if problem.is_empty():
		return false
	var text := "This track needs plugin]pieces that are not here:]}"
	for line in problem.split("\n"):
		text += line.left(38) + "]"
	await Dialog.show(screen, 1, true, text, -1, -1, Dialog.BORDER_COLOUR)  # each line ends with "]": Dialog draws a line only then
	return true


## file_load_replay's copy of the file's 13 words into gameconfig (`cfg`), and its track in td14/td15
## (config "track_data", which stands for the track's file until another track is picked).
static func take_replay(cfg: Dictionary, replay: ReplayFile) -> void:
	cfg["car"] = replay.player_car
	cfg["paint"] = replay.player_paint
	cfg["transmission"] = replay.player_transmission
	cfg["opponent"] = replay.opponent
	cfg["human_opponent"] = replay.human_opponent and replay.opponent != 0
	cfg["opp_car"] = replay.opponent_car if replay.opponent != 0 else ""
	cfg["opp_paint"] = replay.opponent_paint
	cfg["opp_transmission"] = replay.opponent_transmission
	cfg["track"] = replay.track_name
	cfg["track_data"] = replay.track


## stuntsmain's _do_game1 with idle_expired: only when the track editor's files are there
## (file_find "tedit.*"), else back to the title (_prepare_intro); _init_replay (the song stops,
## init_game_state(-1)) and run_game in its idle branch (Game.run_demo): the game folder's DEFAULT.RPL
## (file_load_replay with no path) in the camera mode after the last one, until a key or the replay's
## end. gameconfig and the track are put back afterwards (gameconfigcopy, td20): the demo has its own
## here. run_intro then clears the screen.
func demo() -> void:
	await audio_unload()  # _prepare_intro or _init_replay
	if not _tedit_exists():
		return
	show_waiting()
	await screen.frame()
	var path := FileSelect.file_path(screen.data_dir, "", "DEFAULT", ".rpl")
	var replay := ReplayFile.load_file(path) if path != "" else null
	if replay == null or not replay.plugin_problem(game.plugins).is_empty():
		return
	race_view = await game.run_demo(replay, (game.cameramode + 1) % 4)
	game.free_race()
	race_view = null


## The config's track as the race loads it: track_data (the editor's, a replay's), else from its
## file (with its .TRX); null without one.
func config_track() -> Track:
	return track_of(screen.data_dir, config)


## Config `cfg`'s track as config_track reads it; null without one.
static func track_of(data_dir: String, cfg: Dictionary) -> Track:
	if cfg.get("track_data") is Track:
		return cfg["track_data"]
	var path := track_file(data_dir, cfg)
	return Track.load_file(path) if path != "" else null


## Config `cfg`'s track as track_of reads it, an empty one without a file: what the track menu, the
## intro and the editor show.
static func track_or_empty(data_dir: String, cfg: Dictionary) -> Track:
	var track := track_of(data_dir, cfg)
	if track == null:
		track = Track.new()
		track.items.resize(Track.SIZE * Track.SIZE)
		track.terrain.resize(Track.SIZE * Track.SIZE)
	return track


## _do_game1's track_setup (not for the idle demo): the config's track in td14 / td15 as the race
## loads it; returns the result's low byte (0: the race starts). No track file: 0 (the race's own).
func _track_setup_error() -> int:
	var track := config_track()
	if track == null:
		return 0
	var vm := BtoVm.new()
	var bytes := track.to_bytes()
	for i in 0x385:
		vm.set_far_byte("td14_elem_map_main", i, bytes[i])
		vm.set_far_byte("td15_terr_map_main", i, bytes[0x385 + i])
	return vm.track_setup() & 0xFF


## file_find("tedit.*") in the game folder.
func _tedit_exists() -> bool:
	var dir := DirAccess.open(screen.data_dir)
	if dir == null:
		return false
	for f in dir.get_files():
		if f.to_lower().begins_with("tedit."):
			return true
	return false


## The file of the config's track: the one read when it was picked, else found by path and name.
static func track_file(data_dir: String, cfg: Dictionary) -> String:
	if str(cfg.get("track_file", "")) != "":
		return str(cfg["track_file"])
	return FileSelect.file_path(data_dir, str(cfg["track_dir"]), str(cfg["track"]), ".trk")


## intro_draw_text: the text at (x + 1, y + 1) in `shadow`, then at (x, y) in `colour`.
static func draw_shadowed(b: Bitmap8, font: GameFont, s: String, x: int, y: int, colour: int, shadow: int) -> void:
	b.text(font, s, x + 1, y + 1, shadow)
	b.text(font, s, x, y, colour)


## hiscore_draw_text: the text at the four diagonal neighbours in `outline`, then at (x, y) in `colour`.
static func draw_outlined(b: Bitmap8, font: GameFont, s: String, x: int, y: int, colour: int, outline: int) -> void:
	b.text(font, s, x + 1, y + 1, outline)
	b.text(font, s, x - 1, y + 1, outline)
	b.text(font, s, x + 1, y - 1, outline)
	b.text(font, s, x - 1, y - 1, outline)
	b.text(font, s, x, y, colour)


## show_waiting: "Please Wait..." at y = waitflag, nothing kept.
func show_waiting() -> void:
	Dialog.show(screen, 0, false, text(main_res, "wai"), -1, waitflag, Dialog.BORDER_COLOUR)


## run_intro_looped: the title song (SKIDTITL) over SDTITL's two pictures (run_intro) and, when no key
## ended those, the 3D intro and the credits (screen "intro": setup_intro, load_intro_resources), stopped
## after. Returns run_intro's key, else 1 when a key ended the rest, else 0.
func run_intro_looped() -> int:
	file_load_audiores("skidtitl", "skidms", "TITL")
	var res := screen.load_pvs("sdtitl")
	var wnd := Bitmap8.new()
	var key := await run_intro(res, wnd)
	if key == 0 and screens.has("intro"):
		var intro: Object = screens["intro"].call()
		key = await intro.run(config)
		await audio_unload()  # the last picture stays during the fade
		screen.set_scene(null)
		if intro.has_method("free_nodes"):
			intro.free_nodes()
	else:
		await audio_unload()
	return key


## run_intro: the screen cleared, then "prod" and "titl" each dissolved in and shown for 400 ticks;
## a key ends it and is returned.
func run_intro(res: ResFile, wnd: Bitmap8) -> int:
	screen.video.reset_clip()
	screen.video.clear(0)
	wnd.clear(0)
	var prod := StuntsSprite.parse(res.chunks["prod"])
	waitflag = 0xA0 if prod.pos_y != 0 else 0xB4
	wnd.put_shape(prod)
	var key := await screen.blit_to_video(wnd, -1)
	if key != 0:
		return key
	key = await screen.input_repeat_check(400)
	if key != 0:
		return key
	wnd.clear(0)
	waitflag = 0xB4
	wnd.put_shape(StuntsSprite.parse(res.chunks["titl"]))
	key = await screen.blit_to_video(wnd, -1)
	if key != 0:
		return key
	return await screen.input_repeat_check(400)


## run_menu: SDMSEL's "scrn" (or main_picture) dissolved in, the picked button (main_areas, the
## original's BUTTONS_* by default) framed in a blinking colour; Left and Right (its left and right,
## BUTTON_LEFT/RIGHT) or the mouse pick, Enter or Space returns the button, Esc -1.
func run_menu() -> int:
	var drawn_mode := -1
	var selected := 0
	var drawn := 0xFF
	show_waiting()
	waitflag = 0xB4
	var wnd := Bitmap8.new()
	var picture: StuntsSprite = (main_picture as Callable).call() if main_picture is Callable else null
	wnd.put_shape(picture if picture != null else StuntsSprite.parse(screen.load_pvs("sdmsel").chunks["scrn"]))
	var areas := _menu_areas()
	var x1 := []
	var x2 := []
	var y1 := []
	var y2 := []
	for area in areas:
		x1.append(int(area["x1"]))
		x2.append(int(area["x2"]))
		y1.append(int(area["y1"]))
		y2.append(int(area["y2"]))
	while true:
		if drawn != selected:
			drawn = selected
			await screen.blit_to_video(wnd, drawn_mode)
			drawn_mode = -2
			game.free_race()  # a race left from its replay menu was still shown under the screen
			_blink_time = 0
			_blink_colour = 0
			idle_counter = 0
		var delta := _blink_frame(areas[selected])
		await screen.frame()
		var key := screen.input_checking(delta)
		var hit := screen.hit_test(areas.size(), x1, x2, y1, y2)
		if hit != -1:
			selected = hit
		idle_counter += delta
		if idle_counter > IDLE_TICKS:
			idle_counter = 0
			idle_expired += 1
		if idle_expired != 0:
			selected = 0  # loc_11062: Drive, as if Enter was pressed
			key = MenuScreen.KEY_ENTER_CODE
		match key:
			MenuScreen.KEY_ENTER_CODE, MenuScreen.KEY_SPACE_CODE:
				return selected
			MenuScreen.KEY_ESC_CODE:
				return -1
			MenuScreen.KEY_LEFT_CODE, MenuScreen.KEY_RIGHT_CODE:
				var to := int(areas[selected].get("left" if key == MenuScreen.KEY_LEFT_CODE else "right", selected))
				if to >= 0 and to < areas.size():
					selected = to
	return -1


## main_areas, each with all its keys (a missing one 0, left and right staying put); the
## original's when a plugin left it empty.
func _menu_areas() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in main_areas.size():
		var a: Dictionary = main_areas[i]
		out.append({"x1": int(a.get("x1", 0)), "x2": int(a.get("x2", 0)), "y1": int(a.get("y1", 0)), "y2": int(a.get("y2", 0)), "left": int(a.get("left", i)), "right": int(a.get("right", i))})
	if out.is_empty():
		push_warning("Menus.main_areas is empty: the original's buttons instead.")
		for i in BUTTONS_X1.size():
			out.append({"x1": BUTTONS_X1[i], "x2": BUTTONS_X2[i], "y1": BUTTONS_Y1[i], "y2": BUTTONS_Y2[i], "left": BUTTON_LEFT[i], "right": BUTTON_RIGHT[i]})
	return out


## mouse_timer_sprite_unk: the frame round the picked button, colour A for the second half of each
## 60 ticks and B for the first, drawn when the colour changes. Returns the ticks gone by.
func _blink_frame(area: Dictionary) -> int:
	var delta := screen.timer_get_delta()
	_blink_time += delta
	while _blink_time > 60:
		_blink_time -= 60
	var colour := FRAME_COLOUR_A if _blink_time > 30 else FRAME_COLOUR_B
	if _blink_colour != colour:
		_blink_colour = colour
		screen.video.frame(int(area["x1"]), int(area["y1"]), int(area["x2"]), int(area["y2"]), colour)
	return delta
