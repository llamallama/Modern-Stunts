class_name Menus
extends RefCounted
## The way from the title to a race and back (ported_stuntsmain_, run_intro,
## run_intro_looped, run_menu in seg000.asm); idle, the menus play the demo.

## menu_buttons_x1 ...: drive, car, opponent, track, options.
const BUTTONS_X1 := [105, 66, 5, 190, 255]
const BUTTONS_X2 := [208, 107, 67, 253, 312]
const BUTTONS_Y1 := [119, 77, 114, 76, 116]
const BUTTONS_Y2 := [197, 120, 170, 122, 166]
## The button left and right of each (dseg 280h and 286h).
const BUTTON_LEFT := [1, 2, 4, 0, 3]
const BUTTON_RIGHT := [3, 0, 1, 4, 2]
## The picked button's blinking frame colours (word_407CE, word_407D0).
const FRAME_COLOUR_A := 5
const FRAME_COLOUR_B := 14
## run_menu's idle time-out in ticks (idle_counter > 1770h).
const IDLE_TICKS := 6000

var screen: MenuScreen
var game: Game
## MAIN.RES, read again when the game files changed (GameFiles.version: a
## plugin's layer switched live), so the menus show what a launch would read.
var main_res: ResFile:
	get:
		if _main_res_version != GameFiles.version:
			_main_res_version = GameFiles.version
			_main_res = ResFile.load_file(screen.data_dir.path_join("MAIN.RES"))
		return _main_res
var _main_res: ResFile
var _main_res_version := -1
## gameconfig as set_default_car sets it, as plain data (docs/plugins/menus.md);
## opp_car "" is game_opponentcarid 0xFF, track_dir "" the game folder.
var config := {"car": "COUN", "paint": 0, "transmission": 1, "opponent": 0, "human_opponent": false, "opp_car": "", "opp_paint": 0, "opp_transmission": 0, "track": "DEFAULT", "track_dir": "", "track_file": "", "music": 1, "sound_effects": 1, "replay_dir": "", "replay_name": ""}
## Screens by id, each a Callable making an object with coroutine run(config);
## plugins wrap them through screen_layers (docs/plugins/menus.md).
var screens := {
	"car": func() -> Object: return CarMenu.new(self),
	"opponent": func() -> Object: return OpponentMenu.new(self),
	"opponent_car": func() -> Object: return CarMenu.new(self, int(config["opponent"]), human_entry() if bool(config["human_opponent"]) else {}),
	# run(config, entry := 0): entry 1 opens the editor first (_do_game1)
	"track": func() -> Object: return TrackMenu.new(self),
	"options": func() -> Object: return OptionsMenu.new(self),
	# after Esc in a race; returns "continue", "restart" or "main_menu"
	"replay": func() -> Object: return ReplayPanel.new(self),
	# after a race; returns 1 to drive again, else the main menu
	"evaluation": func() -> Object: return EvalScreen.new(self),
	# the track menu's New/Edit Tracks; leaves the track in config["track_data"]
	"track_editor": func() -> Object: return TrackEditor.new(self),
	# the 3D intro and credits; returns 1 after a key; free_nodes(), if any, is
	# called once the intro's last picture is gone
	"intro": func() -> Object: return Intro.new(self),
	# the Options menu's Controls pages (not in the original's form: ControlsMenu)
	"controls": func() -> Object: return ControlsMenu.new(self),
	# the Options menu's Graphics page (not the original's graphic levels)
	"graphics": func() -> Object: return GraphicsMenu.new(self),
	# the Options menu's Plugins button (not in the original; PluginHost)
	"plugins": func() -> Object: return PluginsPage.new(self),
	# the Options menu's Extras button (not in the original)
	"extras": func() -> Object: return ExtrasMenu.new(self),
	# a plugin's settings; the object's `plugin` (PluginInfo) is set before run
	"plugin_settings": func() -> Object: return PluginSettings.new(self),
}
## Plugins' layers over a screen, by id: {owner, make}, the latest last;
## make(below) gives the screen, where below() makes the one under it.
var screen_layers := {}
## The Extras menu's plugin entries (docs/plugins/menus.md).
var extras: Array[Dictionary] = []
## The Controls page's plugin entries; the game's own "player_1" starts it
## (docs/plugins/menus.md).
var controls: Array[Dictionary] = []
## The in-race Display Options' plugin entries (docs/plugins/menus.md).
var display_options: Array[Dictionary] = []
## {} for run_menu's SDMSEL "scrn", else a plugin's {owner, make}, make() ->
## StuntsSprite drawing its own picture, buttons and all.
var main_picture := {}
## {} for the original's areas of menu_buttons, else a plugin's {owner, areas}:
## five {x1, x2, y1, y2 (inclusive), left, right}.
var main_areas := {}
## Screen ids of the main menu's buttons in run_menu's order ("": Drive).
const MENU_BUTTONS := ["", "car", "opponent", "track", "options"]
## Plugins' main menu buttons after MENU_BUTTONS: {id, area (as main_areas'),
## make (a screen's maker), owner}.
var main_buttons: Array[Dictionary] = []
## The Options menu's buttons in order: "mop" indexes MISC "mop"'s buttons;
## card, plugins and plugin buttons are deviations (docs/plugins/menus.md).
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
## Plugin buttons shown on the Options menu (the rest go to Extras): the box
## keeps the original's top (53), so 53 + 114 + 10n + 8 <= 200 gives n <= 2.
const OPTIONS_CAP := 2
## show_waiting's y (waitflag).
var waitflag := 0xB4
var idle_counter := 0
## The menus' time-out ran out: run_menu picks Drive, which plays the demo.
var idle_expired := 0
## Set by exit_to_dos: run() returns and the program ends.
var quitting := false
## The screen running now: prod, titl, main_menu or a `screens` id; a new one
## has not polled input yet.
var running_screen := "":
	set(id):
		running_screen = id
		screen.polled_frame = -1
## The last file_load_audiores's song, voices, part, restarted on a card switch.
var song := PackedStringArray()
## The race just over (its last picture still shown), for the evaluation screen.
var race_view: TrackView
## end_hiscore's last text picks (word_40D40, end_hiscore_random, word_40D44).
var eval_picks := [0, 0, 0]
## byte_459E0: the last name given for a high score.
var last_name := ""
## byte_3E9DB: the replay panel's focused button (the menu button at first).
var replay_focus := 6
## --rpl-play (debug): the replay panel starts by playing from the start.
var replay_play_at_once := false
## A replay picked in a race whose plugin switches wait for the race to go;
## play_pending plays it.
var replay_after_race: ReplayFile = null
## mouse_timer_sprite_unk's state (word_45D1C, word_45D06).
var _blink := FrameBlinker.new()


func _init(menu_screen: MenuScreen, owner: Game) -> void:
	screen = menu_screen
	game = owner
	controls.append({"id": "player_1", "label": func() -> String: return PlayerBindings.page_title(game.input),
		"run": func(menu: ControlsMenu) -> Variant:
			await menu.edit(PlayerBindings.new(game.input, game.controllers))
			return null})


const MAX_DESCRIPTION := 2048


## locate_text_res: text resource "e" + id of `res`.
static func text(res: ResFile, id: String) -> String:
	if res == null:
		return ""
	var bytes: PackedByteArray = res.chunks.get("e" + id, PackedByteArray())
	return bytes.get_string_from_ascii()


## The lines of a description: the texts ended by "]" (text after the last
## "]" is never drawn). The first MAX_DESCRIPTION characters count.
static func bracket_lines(description: String) -> PackedStringArray:
	var parts := description.left(MAX_DESCRIPTION).split("]")
	parts.remove_at(parts.size() - 1)
	return parts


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
							pass  # not in the original: a track whose .TRX cannot load
						elif _track_setup_error() != 0 and screens.has("track"):
							# _do_game1: a track track_setup rejects goes to run_tracks_menu(1), the
							# editor first, then the track menu, then the main menu
							await with_screen("track", func(menu: Object) -> Variant: return await menu.run(config, 1))
						else:
							await drive()
							await play_pending()
					_:
						await screen.check_input()
						var id := _button_screen(pick)
						if has_screen(id):
							show_waiting()
							await screen.frame()
							var result: Variant = await open(id, config)
							if quitting:
								return
							if result is ReplayFile:
								await play_replay(result)  # run_option_menu's Load Replay
								await play_pending()


## file_load_audiores: song `song_file`, voices `voice`, part `part`, e.g.
## "skidtitl", "skidms", "TITL".
func file_load_audiores(song_file: String, voice: String, part: String) -> void:
	song = PackedStringArray([song_file, voice, part])
	game.sounds.play_song(song)  # the card's (Game.sound), or a plugin's (the menu_song hook)


## audio_unload: the song fades out and stops; the original waits meanwhile.
func audio_unload() -> void:
	song = PackedStringArray()
	game.sounds.stop_song()
	if game.sound == null:
		return
	game.sound.stop_song()
	# the fade takes ~1.5 s of the sound's own timer; the frame clock moves it
	# on when no audio output does
	while game.sound.busy():
		await screen.frame()
		game.sound.advance_timer_if_idle(screen.get_process_delta_time())


## is_audioloaded.
func is_audioloaded() -> bool:
	return (game.sound != null and game.sound.song_loaded()) or game.sounds.song_playing()


## call_exitlist2: the program ends once the screen running returns.
func exit_to_dos() -> void:
	quitting = true


## `entry` into `list` before the entry with id `before`, else at the end.
static func insert_before(list: Array, entry: Dictionary, before: String) -> void:
	for i in list.size():
		if before != "" and list[i]["id"] == before:
			list.insert(i, entry)
			return
	list.append(entry)


## `entry` into options_buttons before id `before` (else at the end).
func add_option(entry: Dictionary, before := "") -> void:
	insert_before(options_buttons, entry, before)


## A plugin's button: not mop's, the sound card's, Game's Extras ("core") or
## Plugins without a run.
static func plugin_option(button: Dictionary) -> bool:
	var id: Variant = button.get("id", "")
	return not (button.has("mop") or button.get("core", false) or id == "card" or (id == "plugins" and not button.has("run")))


## The Options menu's buttons: no plugin buttons past OPTIONS_CAP, then
## Plugins (Game's), Exit to DOS and Done last wherever plugins put theirs.
func options_shown() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var last := {}
	var plugin := 0
	for button in options_buttons:
		var id: String = button.get("id", "")
		if (id == "plugins" and not button.has("run")) or id == "dos" or id == "done":
			last[id] = button
			continue
		if plugin_option(button):
			plugin += 1
			if plugin > OPTIONS_CAP:
				continue
		out.append(button)
	for id in ["plugins", "dos", "done"]:
		if last.has(id):
			out.append(last[id])
	return out


## The plugin buttons past OPTIONS_CAP, in options_buttons' order.
func options_overflow() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for button in options_buttons:
		if plugin_option(button):
			out.append(button)
	return out.slice(OPTIONS_CAP)


## The Extras menu's entries: options_overflow's buttons (run with an
## OptionsMenu), then extras; made anew, as plugins switch live.
func extras_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for button in options_overflow():
		var entry := {"id": button.get("id", ""), "label": button.get("label", ""), "greyed": button.get("greyed", false), "owner": button.get("owner", "")}
		if button.get("run") is Callable:
			var run: Callable = button["run"]
			entry["run"] = func(_menu: Object) -> Variant: return await run.call(OptionsMenu.new(self))
		out.append(entry)
	out.append_array(extras)
	return out


## `entry` into display_options before id `before` (else at the end).
func add_display_option(entry: Dictionary, before := "") -> void:
	insert_before(display_options, entry, before)


## `entry` into extras before id `before` (else at the end).
func add_extra(entry: Dictionary, before := "") -> void:
	insert_before(extras, entry, before)


## `entry` into controls before id `before` (else at the end).
func add_control(entry: Dictionary, before := "") -> void:
	insert_before(controls, entry, before)


## An entry greyed: with no run Callable when `needs_run`, else as its
## "greyed" says.
func entry_greyed(entry: Dictionary, needs_run := true) -> bool:
	if needs_run and not (entry.get("run") is Callable):
		return true
	var greyed: Variant = entry.get("greyed", false)
	return bool(entry_call(entry, "greyed")) if greyed is Callable else bool(greyed)


## Field `key` of a plugin's menu entry called with `args` as its plugin's code
## (PluginHost.acting), so what it registers is that plugin's.
func entry_call(entry: Dictionary, key: String, args := []) -> Variant:
	var owner := _entry_owner(entry)
	if owner.is_empty():
		return (entry[key] as Callable).callv(args)
	return PluginHost.call_as(owner, entry[key] as Callable, args)


## entry_call's, `key`'s callable awaited (an entry's run).
func entry_run(entry: Dictionary, key: String, args := []) -> Variant:
	var owner := _entry_owner(entry)
	if owner.is_empty():
		return await (entry[key] as Callable).callv(args)
	var was := PluginHost.acting
	PluginHost.acting = owner
	var out: Variant = await (entry[key] as Callable).callv(args)
	PluginHost.acting = was
	return out


func _entry_owner(entry: Dictionary) -> String:
	return str(entry.get("owner", ""))


## The opponent menu's second player (SimRegistry.opponent_entry), {} without.
func human_entry() -> Dictionary:
	if game == null or game.plugins == null:
		return {}
	return game.plugins.sim.opponent_entry()


## Runs screen `id` on `cfg`; returns what its run returns.
func open(id: String, cfg: Dictionary) -> Variant:
	return await with_screen(id, func(made: Object) -> Variant: return await made.run(cfg))


## Screen `id` made, each layer as its own plugin's code, and given to
## `use`(screen) as the top layer's (PluginHost.acting); returns use's result.
func with_screen(id: String, use: Callable) -> Variant:
	var made: Object = _screen_maker(id).call()
	var was := PluginHost.acting
	var was_running := running_screen
	PluginHost.acting = _screen_owner(id)
	running_screen = id
	var out: Variant = await use.call(made)
	PluginHost.acting = was
	running_screen = was_running
	return out


## A core screen or a plugin's main menu button's.
func has_screen(id: String) -> bool:
	return screens.has(id) or _main_button(id) != {}


## The maker of screen `id`: the core's, or a main button's, under its layers.
func _screen_maker(id: String) -> Callable:
	var button := _main_button(id)
	var maker: Callable = PluginHost.owned(button["owner"], button["make"]) if button != {} else screens[id]
	for layer: Dictionary in screen_layers.get(id, []):
		maker = PluginHost.owned(layer["owner"], (layer["make"] as Callable).bind(maker))
	return maker


func _screen_owner(id: String) -> String:
	var layers: Array = screen_layers.get(id, [])
	if not layers.is_empty():
		return layers[-1]["owner"]
	return _main_button(id).get("owner", "")


func _main_button(id: String) -> Dictionary:
	for button in main_buttons:
		if button["id"] == id:
			return button
	return {}


## The screen id of the main menu's button `pick`, "" for Drive.
func _button_screen(pick: int) -> String:
	if pick < MENU_BUTTONS.size():
		return MENU_BUTTONS[pick]
	return main_buttons[pick - MENU_BUTTONS.size()]["id"]


## Everything plugin `owner` put in the menus taken out (PluginHost._unload).
func remove_owner(owner: String) -> void:
	var owned := func(item: Dictionary) -> bool: return item.get("owner", "") == owner
	for table: Array in [options_buttons, extras, controls, display_options, main_buttons]:
		for i in range(table.size() - 1, -1, -1):
			if owned.call(table[i]):
				table.remove_at(i)
	for id: String in screen_layers.keys():
		screen_layers[id] = (screen_layers[id] as Array).filter(func(l: Dictionary) -> bool: return not owned.call(l))
		if screen_layers[id].is_empty():
			screen_layers.erase(id)
	if owned.call(main_picture):
		main_picture = {}
	if owned.call(main_areas):
		main_areas = {}


## stuntsmain from _do_game1: the race, OpponentTime, then the evaluation until
## it says the main menu; its Drive races again.
func drive() -> void:
	await _drive_with(config)


## stuntsmain's races with `cfg`, the first already running when `first` is
## given (a replay loaded from the options).
func _drive_with(cfg: Dictionary, first: TrackView = null) -> void:
	while true:
		if first != null:
			race_view = first
			first = null
		else:
			await audio_unload()  # _init_replay
			if await start_refused(str(cfg["car"]), track_of(screen.data_dir, cfg), _opp_car_of(cfg)):
				return
			show_waiting()
			await screen.frame()
			race_view = await game.run_game(cfg)
		var end := await _until_race_ends(cfg)
		var choice: Variant = 2
		while true:
			if end == "main_menu":
				# byte_43966 0: no evaluation; the race's picture stays until the main menu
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
			# View Replay (byte_43966 4): run_game again in replay mode, until its menu
			# goes back to the evaluation, drives on or goes to the main menu
			show_waiting()
			await screen.frame()
			race_view = game.view_replay()
			end = await _until_race_ends(cfg)
		game.free_race()
		race_view = null
		if choice != 1:
			return


## run_game's loop: "rbf" and the replay panel until the race ends ("ended"),
## or the panel goes to "main_menu" or "evaluation"; others drive on.
func _until_race_ends(cfg: Dictionary) -> String:
	while true:
		if race_view.buffer_full:
			# run_game at byte_46467: "rbf"; any answer but the first ends the drive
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


## stuntsmain after Load Replay (var_A 1): run_game in replay mode with its own
## gameconfig, no evaluation after unless driven again from its menu.
func play_replay(replay: ReplayFile) -> void:
	await audio_unload()
	var cfg := config.duplicate()
	take_replay(cfg, replay)
	if await start_refused(replay.player_car, replay.track, replay.opponent_car_or_none()):
		return
	var view := game.run_replay(replay)
	view.escaped = true
	await _drive_with(cfg, view)


## A replay whose sim or track plugins differ from those running: true (not
## loaded) unless the player takes the switches that fix it (plugin_switches).
func replay_refused(replay: ReplayFile) -> bool:
	var host := game.plugins if game != null else null
	var problem := replay.plugin_problem(host)
	if problem.is_empty():
		return false
	var switches := replay.plugin_switches(host)
	if not switches.is_empty():
		if not await _take_switches(switches):
			return true
		if not await PluginsPage.agree_outside(self, switches[0]):
			return true
		if game.in_race():
			replay_after_race = replay  # race plugins switch only outside a race
			return true
		problem = await _switch_for(replay, switches)
		if problem.is_empty():
			return false
	await _refuse(problem)
	return true


## Why a race with `car_id` (and `opp_car`, "" for none) on `track` cannot
## start, "" when it can.
func start_problem(car_id: String, track: Track, opp_car := "") -> String:
	if track == null:
		return "The track file is not a track"
	for id in [car_id, opp_car]:
		if id != "" and not _car_loads(str(id)):
			return "Car %s cannot load" % id
	var pre := ResFile.load_file(screen.data_dir.path_join("GAME.PRE"))
	if pre == null or not pre.chunks.has("wall") or not pre.chunks.has("plan"):
		return "GAME.PRE has no wall and plan"
	return ""


func _opp_car_of(cfg: Dictionary) -> String:
	return str(cfg["opp_car"]) if int(cfg["opponent"]) != 0 else ""


func _car_loads(id: String) -> bool:
	var car_dir := StuntsData.car_dir(screen.data_dir, id)
	return CarData.load_car(car_dir, id) != null and StuntsData.load_car_shape(car_dir, id) != null


## start_problem's dialog until a key; true when the race cannot start.
func start_refused(car_id: String, track: Track, opp_car := "") -> bool:
	var problem := start_problem(car_id, track, opp_car)
	if problem.is_empty():
		return false
	var line := PluginsPage.fit(screen.font, problem.left(PROBLEM_LINE_CHARS))
	await Dialog.show(screen, 1, true, "This race cannot start:]}" + line + "]", -1, -1, Dialog.BORDER_COLOUR)
	return true


## Makes `switches` ([on, off] PluginInfo lists); what still keeps `replay`
## from playing (plugin_problem).
func _switch_for(replay: ReplayFile, switches: Array) -> String:
	for info: PluginInfo in switches[1]:
		await game.plugins.switch(info, false)
	for info: PluginInfo in switches[0]:
		await game.plugins.switch(info, true)
	return replay.plugin_problem(game.plugins)


## Says why a replay does not play until a key, one `problem` line each.
func _refuse(problem: String) -> void:
	var lines := _problem_lines(problem)
	var text := "This replay does not match]the plugins running:]}" + fit_lines(lines, 2 * (screen.font.height() + 2) + 4, problem.count("\n") + 1)
	await Dialog.show(screen, 1, true, text, -1, -1, Dialog.BORDER_COLOUR)


const PROBLEM_LINES := 64
const PROBLEM_LINE_CHARS := 38


## The problem text's first PROBLEM_LINES lines, each cut to what shows; a
## sidecar can make the text huge, so the rest is never split.
static func bounded_lines(problem: String) -> PackedStringArray:
	var lines := PackedStringArray()
	var at := 0
	while lines.size() < PROBLEM_LINES:
		var end := problem.find("\n", at)
		var stop := problem.length() if end < 0 else end
		lines.append(problem.substr(at, mini(stop - at, PROBLEM_LINE_CHARS)))
		if end < 0:
			break
		at = end + 1
	return lines


func _problem_lines(problem: String) -> PackedStringArray:
	var lines := PackedStringArray()
	for line in bounded_lines(problem):
		lines.append(PluginsPage.fit(screen.font, line))
	return lines


## `lines` as dialog text, each ending in "]": those that fit on screen beside
## `fixed` pixels of box, the last then counting the rest.
func fit_lines(lines: PackedStringArray, fixed: int, total := -1) -> String:
	var room := maxi(1, (200 - 16 - fixed) / (screen.font.height() + 2))  # 16: the box's frame
	return fit_room(lines, room, total)


## `lines` cut to `room` rows; `total` (if more than lines) counts the rest.
static func fit_room(lines: PackedStringArray, room: int, total := -1) -> String:
	var count := maxi(total, lines.size())
	var shown := lines
	if count > room:
		shown = lines.slice(0, room - 1)
		shown.append("and %d more" % (count - room + 1))
	return "]".join(shown) + "]"


## Asks whether to make `switches` ([on, off] PluginInfo lists); true for yes.
func _take_switches(switches: Array) -> bool:
	var lines := PackedStringArray()
	for info: PluginInfo in switches[0]:
		lines.append(PluginsPage.fit(screen.font, info.name + ": On"))
	for info: PluginInfo in switches[1]:
		lines.append(PluginsPage.fit(screen.font, info.name + ": Off"))
	var line_h := screen.font.height() + 2
	var text := "This replay needs these]plugins switched:]}" + fit_lines(lines, 4 * line_h + 8)
	text += "}[Switch and load][Cancel]"
	var r := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [], 0)
	await screen.check_input()
	return r == 0


## Plays replay_after_race once the race that picked it has gone, after the
## switches the player took for it.
func play_pending() -> void:
	while replay_after_race != null:
		var replay := replay_after_race
		replay_after_race = null
		game.free_race()
		var switches := replay.plugin_switches(game.plugins)
		var problem := replay.plugin_problem(game.plugins)
		if not switches.is_empty():
			problem = await _switch_for(replay, switches)
		if problem.is_empty():
			await play_replay(replay)
		else:
			await _refuse(problem)


## A track whose .TRX cannot load (TrackRegistry.problem): a dialog says why
## until a key; true then (not taken, raced or edited).
func track_refused(track: Track) -> bool:
	if track == null or (track.pieces.is_empty() and track.sidecar_problem.is_empty()):
		return false
	var problem := TrackRegistry.problem(game.plugins if game != null else null, track)
	if problem.is_empty():
		return false
	var lines := _problem_lines(problem)
	var text := "This track needs plugin]pieces that are not here:]}" + fit_lines(lines, 2 * (screen.font.height() + 2) + 4, problem.count("\n") + 1)
	await Dialog.show(screen, 1, true, text, -1, -1, Dialog.BORDER_COLOUR)  # each line ends with "]": Dialog draws a line only then
	return true


## file_load_replay: the file's 13 gameconfig words into `cfg`, its track in
## "track_data" (standing for the track's file until another is picked).
static func take_replay(cfg: Dictionary, replay: ReplayFile) -> void:
	cfg["car"] = replay.player_car
	cfg["paint"] = replay.player_paint
	cfg["transmission"] = replay.player_transmission
	cfg["opponent"] = replay.opponent
	cfg["human_opponent"] = replay.human_opponent and replay.opponent != 0
	cfg["opp_car"] = replay.opponent_car_or_none()
	cfg["opp_paint"] = replay.opponent_paint
	cfg["opp_transmission"] = replay.opponent_transmission
	cfg["track"] = replay.track_name
	cfg["track_data"] = replay.track


## _do_game1 with idle_expired: without "tedit.*" back to the title; else the
## game folder's DEFAULT.RPL in the next camera mode until a key or its end.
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
	if not start_problem(replay.player_car, replay.track, replay.opponent_car_or_none()).is_empty():
		return
	race_view = await game.run_demo(replay, (game.cameramode + 1) % 4)
	game.free_race()
	race_view = null


## The config's track as the race loads it: track_data (the editor's, a
## replay's), else its file (with its .TRX); null without one.
func config_track() -> Track:
	return track_of(screen.data_dir, config)


## Config `cfg`'s track as config_track reads it; null without one.
static func track_of(data_dir: String, cfg: Dictionary) -> Track:
	if cfg.get("track_data") is Track:
		return cfg["track_data"]
	var path := track_file(data_dir, cfg)
	return Track.load_file(path) if path != "" else null


## track_of's track, else an empty one: what the track menu, the intro and
## the editor show.
static func track_or_empty(data_dir: String, cfg: Dictionary) -> Track:
	var track := track_of(data_dir, cfg)
	if track == null:
		track = Track.new()
		track.items.resize(Track.SIZE * Track.SIZE)
		track.terrain.resize(Track.SIZE * Track.SIZE)
	return track


## _do_game1's track_setup on the config's track; its low byte (0: the race
## starts). No track file: 0.
func _track_setup_error() -> int:
	var track := config_track()
	if track == null:
		return 0
	var vm := BtoVm.new()
	var bytes := track.to_bytes()
	Track.load_maps(vm, bytes, 0, bytes, Track.MAP_BYTES)
	vm.attach_native()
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


## The config's track file: the one read when picked, else by path and name.
static func track_file(data_dir: String, cfg: Dictionary) -> String:
	if str(cfg.get("track_file", "")) != "":
		return str(cfg["track_file"])
	return FileSelect.file_path(data_dir, str(cfg["track_dir"]), str(cfg["track"]), ".trk")


## intro_draw_text: at (x + 1, y + 1) in `shadow`, then at (x, y) in `colour`.
static func draw_shadowed(b: Bitmap8, font: GameFont, s: String, x: int, y: int, colour: int, shadow: int) -> void:
	b.text(font, s, x + 1, y + 1, shadow)
	b.text(font, s, x, y, colour)


## hiscore_draw_text: the four diagonal neighbours in `outline`, then `colour`.
static func draw_outlined(b: Bitmap8, font: GameFont, s: String, x: int, y: int, colour: int, outline: int) -> void:
	b.text(font, s, x + 1, y + 1, outline)
	b.text(font, s, x - 1, y + 1, outline)
	b.text(font, s, x + 1, y - 1, outline)
	b.text(font, s, x - 1, y - 1, outline)
	b.text(font, s, x, y, colour)


## show_waiting: "Please Wait..." at y = waitflag, nothing kept.
func show_waiting() -> void:
	Dialog.show(screen, 0, false, text(main_res, "wai"), -1, waitflag, Dialog.BORDER_COLOUR)


## run_intro_looped: the title song over run_intro, then screen "intro" when
## no key ended it; run_intro's key, else 1 when a key ended the rest, else 0.
func run_intro_looped() -> int:
	file_load_audiores("skidtitl", "skidms", "TITL")
	var res := screen.load_pvs("sdtitl")
	if res == null or not res.chunks.has("prod") or not res.chunks.has("titl"):
		await audio_unload()  # the menu then loads its own song
		return 1
	var wnd := Bitmap8.new()
	var key := await run_intro(res, wnd)
	if key == 0 and screens.has("intro"):
		key = int(await with_screen("intro", _run_intro_screen))
	else:
		await audio_unload()
	return key


## The intro screen's run; its free_nodes once its last picture is gone.
func _run_intro_screen(intro: Object) -> int:
	var key: int = await intro.run(config)
	await audio_unload()  # the last picture stays during the fade
	screen.set_scene(null)
	if intro.has_method("free_nodes"):
		intro.free_nodes()
	return key


## run_intro: the screen cleared, "prod" and "titl" each dissolved in for 400
## ticks; a key ends it and is returned.
func run_intro(res: ResFile, wnd: Bitmap8) -> int:
	running_screen = "prod"
	screen.video.reset_clip()
	screen.video.clear(0)
	wnd.clear(0)
	var prod := StuntsSprite.parse(res.chunks["prod"])
	if prod == null:
		return 1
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
	running_screen = "titl"
	var titl := StuntsSprite.parse(res.chunks["titl"])
	if titl != null:
		wnd.put_shape(titl)
	key = await screen.blit_to_video(wnd, -1)
	if key != 0:
		return key
	return await screen.input_repeat_check(400)


## run_menu: SDMSEL's "scrn" (or a plugin's main_picture), the picked area's
## frame blinking; Enter or Space returns the button, Esc -1.
func run_menu() -> int:
	var drawn_mode := -1
	var selected := 0
	var drawn := 0xFF
	running_screen = "main_menu"
	show_waiting()
	waitflag = 0xB4
	var wnd := Bitmap8.new()
	var picture: StuntsSprite = _plugin_picture()
	if picture == null:
		var sel := screen.load_pvs("sdmsel")
		if sel != null and sel.chunks.has("scrn"):
			picture = StuntsSprite.parse(sel.chunks["scrn"])
	if picture != null:
		wnd.put_shape(picture)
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
			_blink.reset()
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


## The main menu's picture that a plugin draws, null for the original's.
func _plugin_picture() -> StuntsSprite:
	if main_picture.is_empty():
		return null
	var picture: Variant = PluginHost.call_as(main_picture["owner"], main_picture["make"])
	return picture if picture is StuntsSprite else null


## The five buttons' areas, then each main button's, with every key (missing:
## 0, left/right staying put).
func _menu_areas() -> Array[Dictionary]:
	var given: Array = (main_areas["areas"] as Array).duplicate() if not main_areas.is_empty() else default_areas()
	for button in main_buttons:
		given.append(button["area"])
	var out: Array[Dictionary] = []
	for i in given.size():
		var a: Dictionary = given[i]
		out.append({"x1": int(a.get("x1", 0)), "x2": int(a.get("x2", 0)), "y1": int(a.get("y1", 0)), "y2": int(a.get("y2", 0)), "left": int(a.get("left", i)), "right": int(a.get("right", i))})
	return out


## The original's main menu buttons.
static func default_areas() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in BUTTONS_X1.size():
		out.append({"x1": BUTTONS_X1[i], "x2": BUTTONS_X2[i], "y1": BUTTONS_Y1[i], "y2": BUTTONS_Y2[i], "left": BUTTON_LEFT[i], "right": BUTTON_RIGHT[i]})
	return out


## mouse_timer_sprite_unk: the picked frame in colour A for the second half of
## each 60 ticks, B the first, drawn on change; returns the ticks gone by.
func _blink_frame(area: Dictionary) -> int:
	return _blink.frame(screen, int(area["x1"]), int(area["y1"]), int(area["x2"]), int(area["y2"]))
