extends "res://tools/plugin_test_base.gd"
## The plugin API through a test plugin: its calls, refusals and switch-off,
## after which nothing may name or reach it; then the core's plugin plumbing.

const TEST_ID := "api_test"
const TEST_CFG := """[plugin]
id="api_test"
name="API test"
version="1.0"
api=1
entry="main.gd"
layers=["view"]
default_on=false

[options]
loud={"type": "bool", "default": true}
level={"type": "int", "min": 1, "max": 5, "default": 2}
laps={"type": "int", "min": 1, "max": 9, "default": 3, "race": true}
"""
const TEST_MAIN := """extends StuntsPlugin

var heard := []

func _plugin_loaded() -> void:
	add_hook("race_start", race_started, 5)
	provide("api_test.service", self)

func _game_quit() -> void:
	pass

func race_started(_about: Dictionary) -> void:
	pass

func _setting_changed(key: String, value: Variant) -> void:
	heard.append([key, value])

var holds := []
var fed := []
var kept_feed: Object

func _input_frame(feed: InputFeedApi, _delta: float) -> void:
	kept_feed = feed
	for action: String in holds:
		fed.append(feed.set_held("test", action, true))

var kept_menus: Object

func _menus_ready(menus: MenusApi) -> void:
	kept_menus = menus
"""
## A second plugin that records the setting changes it hears.
const OTHER_ID := "api_other"
const OTHER_CFG := """[plugin]
id="api_other"
name="API other"
version="1.0"
api=1
entry="main.gd"
default_on=false
"""
const OTHER_MAIN := """extends StuntsPlugin

var heard := []
var kept_menus: Object

func _menus_ready(menus: MenusApi) -> void:
	kept_menus = menus

func _setting_changed(key: String, value: Variant) -> void:
	heard.append([key, value])
"""

## A plugin that calls unavailable; it depends on api_other, so that
## plugin's switch-off unloads it.
const GONE_ID := "api_gone"
const GONE_CFG := """[plugin]
id="api_gone"
name="API gone"
version="1.0"
api=1
entry="main.gd"
depends=["api_other"]
default_on=false
"""
const GONE_MAIN := """extends StuntsPlugin
"""

## The plugins in docs/plugin_examples: one for each group and the menus;
## Boost covers race.
const EXAMPLE_IDS := ["race_tips", "race_counter", "gold_car", "helicopter", "crash_bell", "horn",
	"greeting"]

const HELPER := """extends RefCounted

func answer() -> int:
	return 42
"""


## The warnings logged since the last take(), to count a call's refusals.
class Warnings:
	extends Logger
	var _lines := PackedStringArray()
	var _lock := Mutex.new()

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			return
		_lock.lock()
		_lines.append(rationale if rationale != "" else code)
		_lock.unlock()

	func take() -> PackedStringArray:
		_lock.lock()
		var out := _lines
		_lines = PackedStringArray()
		_lock.unlock()
		return out


## An object whose variables the state copies keep for race code.
class KeptState:
	extends RefCounted
	var laps := 0


## A card that plays every note and records the ones it ends.
class NoteCard:
	extends SoundBackend
	var ended := []

	func note_on(_channel: int, _note: int, _velocity: int, _instrument: Variant) -> bool:
		return true

	func note_off(channel: int, note: int) -> void:
		ended.append([channel, note])


## Holds the test plugin's folder, which goes with it.
var _temp: DirAccess
var _warnings := Warnings.new()


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_make_game()
	OS.add_logger(_warnings)
	var examples := ProjectSettings.globalize_path("res://../docs/plugin_examples")
	_host.discover(PackedStringArray([_write_test_plugin(), examples]))
	var info := _found(TEST_ID)
	if info == null:
		print("FAIL the test plugin was not found")
		finish(2)
		return
	await _check_basics(info)
	await _check_after_off(info)
	await _check_fail(info)
	await _check_unavailable(info, _found(GONE_ID), _found(OTHER_ID))
	await _check_settings(info, _found(OTHER_ID))
	await _check_sound(info, _found(OTHER_ID))
	await _check_input(info, _found(OTHER_ID))
	await _check_views(info, _found(OTHER_ID))
	await _check_race_view(info)
	await _check_menus(info, _found(OTHER_ID))
	await _check_rewind(info)
	var game_dir := OS.get_environment("STUNTS_DIR")
	if FileAccess.file_exists(game_dir.path_join("GAME1.P3S")):
		_open_game_folder(game_dir)
		await _check_files(info)
		await _check_game_files(info)
		await _check_examples()
		_close_game_folder()
		await _check_race(info, _found(OTHER_ID))
		await _check_decals(info, _found(OTHER_ID))
	else:
		_expect(false, "the files and race checks need the game folder in STUNTS_DIR")
	await _check_music(info)
	await _check_lights(info)
	await _check_rumble_switch(info)
	_check_respawn()
	_check_path()
	_check_input_tables()
	_check_seat_devices()
	_check_camera_offset()
	_check_camera_offset_hostile()
	_check_dashboard_base()
	_check_evaluation_lines()
	_check_shading_markers()
	_check_surface_compose()
	_check_material_compose()
	_check_option_problem()
	_check_replay_round_trip()
	_check_state_copy()
	_check_rewind_copies()
	_check_record_shift()
	_check_outside_start()
	_check_device_check()
	finish(1 if _bad else 0)


## The test plugin's folder in a temporary folder; returns its parent.
func _write_test_plugin() -> String:
	_temp = DirAccess.create_temp("stunts_api_plugin")
	var base := _temp.get_current_dir()
	DirAccess.make_dir_absolute(base.path_join(TEST_ID))
	var dir := base.path_join(TEST_ID)
	DirAccess.make_dir_absolute(dir.path_join("sub"))
	var files := {"plugin.cfg": TEST_CFG, "main.gd": TEST_MAIN, "helper.gd": HELPER,
		"a.txt": "text a", "sub/b.txt": "text b"}
	for file: String in files:
		var f := FileAccess.open(dir.path_join(file), FileAccess.WRITE)
		f.store_string(files[file])
	var image := Image.create_empty(2, 3, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	image.save_png(dir.path_join("pic.png"))
	var wav := AudioStreamWAV.new()
	wav.data = PackedByteArray([0, 0, 0, 0])
	wav.save_to_wav(dir.path_join("beep.wav"))
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var scene := Node3D.new()
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	scene.add_child(box)
	doc.append_from_scene(scene, state)
	doc.write_to_filesystem(state, dir.path_join("scene.glb"))
	scene.free()
	var other := base.path_join(OTHER_ID)
	DirAccess.make_dir_absolute(other)
	FileAccess.open(other.path_join("plugin.cfg"), FileAccess.WRITE).store_string(OTHER_CFG)
	FileAccess.open(other.path_join("main.gd"), FileAccess.WRITE).store_string(OTHER_MAIN)
	var gone := base.path_join(GONE_ID)
	DirAccess.make_dir_absolute(gone)
	FileAccess.open(gone.path_join("plugin.cfg"), FileAccess.WRITE).store_string(GONE_CFG)
	FileAccess.open(gone.path_join("main.gd"), FileAccess.WRITE).store_string(GONE_MAIN)
	return base


## Each example loads, is found while on, and leaves nothing once off.
func _check_examples() -> void:
	var ids := EXAMPLE_IDS.filter(func(id: String) -> bool: return _found(id) != null)
	_expect(ids == EXAMPLE_IDS, "the examples are found: %s" % [ids])
	for id: String in ids:
		var info := _found(id)
		await _host.switch(info, true)
		if info.plugin == null or not info.failed.is_empty():
			_expect(false, "%s loads (%s)" % [id, info.failed if info.failed != "" else info.skipped])
			continue
		_check_on(info, "switched on")
		await _off(info)


## The basic calls while on: hooks, services and features; a race hook stays
## put in a race. Switching off leaves nothing and runs the record's undo.
func _check_basics(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var plugin := info.plugin
	if plugin == null:
		_expect(false, "the test plugin loads (%s)" % [info.failed if info.failed != "" else info.skipped])
		return
	_check_on(info, "switched on")
	var undone := []
	plugin._record.add(func() -> void: undone.append(true))
	var quit := Callable(plugin, "_game_quit")
	var started := Callable(plugin, "race_started")
	var got := [plugin.add_hook("no_such_hook", started, 0), plugin.add_hook("race_start", started, 0),
		plugin.add_hook("game_quit", quit, 3), _host._hooks["game_quit"].map(func(e: Array) -> int: return e[0]),
		plugin.remove_hook("race_end", started), plugin.remove_hook("race_start", started),
		plugin.add_hook("race_start", started, 5)]
	_expect(got == [false, false, true, [3], false, true, true],
		"add_hook and remove_hook: unknown, repeat, moved, not joined, left, again %s" % [got])
	var tick_end := func(_sim: Object) -> void: pass
	_set_racing(true)
	var in_race := [plugin.add_hook("sim_tick_end", tick_end, 0), plugin.add_hook("race_end", started, 0)]
	_set_racing(false)
	_expect(in_race == [false, true], "in a race: no race hook, other hooks %s" % [in_race])
	plugin.remove_hook("race_end", started)
	got = [plugin.own_id(), plugin.has_feature("hooks"), plugin.has_feature("no_such_feature"),
		plugin.has_plugin(TEST_ID), plugin.has_plugin(TEST_ID, "9.9"), plugin.service("api_test.service") == plugin,
		plugin.service("no_such_service") == null, plugin.provide("api_test.service", plugin)]
	_expect(got == [TEST_ID, true, false, true, false, true, true, false], "the basic calls %s" % [got])
	await _off(info)
	_expect(undone == [true], "switch-off ran the record's undo")


## After switch-off own_id still answers; every other call does nothing.
func _check_after_off(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var plugin := info.plugin
	await _off(info)
	var started := Callable(plugin, "race_started")
	var got := [plugin.own_id(), plugin.has_feature("hooks"), plugin.has_plugin(TEST_ID),
		plugin.provide("late", plugin), plugin.service("api_test.service"),
		plugin.add_hook("race_end", started, 0), plugin.remove_hook("race_start", started)]
	plugin.fail("late")
	_expect(got == [TEST_ID, false, false, false, null, false, false] and info.failed == "",
		"calls after switch-off: %s, failed \"%s\"" % [got, info.failed])


## fail takes the plugin's entries out and runs the record's undo.
func _check_fail(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var plugin := info.plugin
	var undone := []
	plugin._record.add(func() -> void: undone.append(true))
	plugin.race.add_entity_kind("api_test.kind", {})
	plugin.race.add_piece("piece", {"stand_in": 1})
	plugin.fail("a test")
	var left := _holders(info.id, plugin)
	_expect(info.failed == "a test" and undone == [true] and left.is_empty(),
		"fail: \"%s\", undo ran %s, left in %s" % [info.failed, undone == [true], left])
	await _host.switch(info, false)


## unavailable takes the plugin out as fail does, with no warning, and off the
## Plugins page's list for the launch; after switch-off it warns.
func _check_unavailable(info: PluginInfo, gone: PluginInfo, other: PluginInfo) -> void:
	await _host.switch(other, true)
	await _host.switch(gone, true)
	var plugin := gone.plugin
	var undone := []
	plugin._record.add(func() -> void: undone.append(true))
	plugin.race.add_entity_kind("api_gone.kind", {})
	_warnings.take()
	plugin.unavailable("a device test")
	var left := _holders(gone.id, plugin)
	var warned := _warnings.take().size()
	_expect(gone.failed == "a device test" and gone.unavailable and undone == [true] and left.is_empty()
		and warned == 0 and not gone in _host.listed() and gone in _host.found,
		"unavailable: \"%s\", undo ran %s, left in %s, %d warnings" % [gone.failed, undone == [true], left, warned])
	await _host.switch(other, false)
	await _host.switch(other, true)
	_expect(gone.unavailable and gone.plugin == null and not gone in _host.listed(),
		"another plugin switched; the unavailable one stays unlisted and unloaded")
	await _host.switch(gone, true)
	_expect(gone.plugin == null and not gone in _host.listed(), "an unavailable plugin does not switch on again")
	var why := _host._needs(GONE_ID, "which is not loading")
	_expect(why == "needs plugin api_gone, which this device can't run", "its dependents' reason: %s" % why)
	await _host.switch(other, false)
	await _host.switch(info, true)
	plugin = info.plugin
	await _off(info)
	plugin.unavailable("late")
	_expect(not info.unavailable and _warnings.take().size() == 1, "unavailable after switch-off warns")


## settings: options and other settings, refusals with one warning each, the
## plugin's own changes heard, and switch-off removing only the added options.
func _check_settings(info: PluginInfo, other_info: PluginInfo) -> void:
	await _host.switch(info, true)
	await _host.switch(other_info, true)
	var plugin := info.plugin
	var other := other_info.plugin
	var settings := plugin.settings
	_warnings.take()
	var got := [settings.value("loud"), settings.value("level"), settings.value("free"),
		settings.value("free", 7), settings.value("level", 4), settings.set_value("level", 5),
		settings.value("level"), settings.set_value("free", [1, "a", {"k": 2.5}]), settings.value("free"),
		settings.set_value("map", {"x": true}), settings.value("map"), settings.spec_of("level")["max"],
		settings.spec_of("free")]
	var want := [true, 2, null, 7, 4, true, 5, true, [1, "a", {"k": 2.5}], true, {"x": true}, 5, {}]
	_expect(got == want and _warnings.take().is_empty(), "settings reads and sets %s" % [got])
	var node := Node.new()
	got = [settings.set_value("loud", 1), settings.set_value("level", 9), settings.set_value("free", node),
		settings.set_value("free", [func() -> void: pass]), settings.value("level")]
	node.free()
	_expect(got == [false, false, false, false, 5] and _warnings.take().size() == 4,
		"settings refuses values that do not fit %s" % [got])
	var choice := {"type": "choice", "choices": ["a", "b"], "default": "b"}
	got = [settings.add("mode", choice), settings.value("mode"), settings.add("", choice),
		settings.add("mode", choice), settings.add("loud", choice), settings.add("bad", {"type": "x"}),
		settings.remove("loud"), settings.remove("nope"), settings.remove("mode"), settings.spec_of("mode"),
		settings.add("mode", choice)]
	_expect(got == [true, "b", false, false, false, false, false, false, true, {}, true]
		and _warnings.take().size() == 6, "settings adds and removes options %s" % [got])
	plugin.heard.clear()
	got = [settings.set_value("level", 3), settings.set_value("level", 3), settings.set_value("free", "x"),
		other.settings.set_value("level", 1)]
	_expect(got == [true, true, true, true] and plugin.heard == [["level", 3], ["free", "x"]]
		and other.heard == [["level", 1]], "setting_changed: own new values only %s, %s" % [plugin.heard, other.heard])
	_host.use_race_options({TEST_ID: {"laps": 6}}, plugin)
	got = [settings.value("laps"), settings.value("level")]
	_host.end_race_options(plugin)
	_expect(got == [6, 3] and settings.value("laps") == 3, "settings.value gives a race's recorded value %s" % [got])
	await _off(info)
	await _host.switch(other_info, false)
	got = [settings.value("level"), settings.set_value("level", 4), settings.add("late", choice),
		settings.remove("mode"), settings.spec_of("level")]
	_expect(got == [null, false, false, false, {}] and _warnings.take().size() == got.size(),
		"settings after switch-off %s" % [got])
	_expect(info.option_spec("mode").is_empty() and _game.settings.plugin_option(TEST_ID, "level") == 3
		and _game.settings.plugin_option(TEST_ID, "free") == "x", "switch-off removes added options, keeps values")


## sound: handles that only their plugin can use, each refusal with one
## warning, events, notes, the menu song's owner, and switch-off stopping it.
func _check_sound(info: PluginInfo, other_info: PluginInfo) -> void:
	await _host.switch(info, true)
	await _host.switch(other_info, true)
	var plugin := info.plugin
	var sound := plugin.sound
	var other := other_info.plugin.sound
	# Godot plays nothing outside the scene tree, where the test's game is, so
	# the sounds are music that waits for the music switch.
	_game.settings.set_effects(1)
	_game.settings.set_music(0)
	var tone := AudioStreamWAV.new()
	var silence := PackedByteArray()
	silence.resize(800)
	tone.data = silence
	tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
	tone.loop_end = silence.size()
	_warnings.take()
	var h := sound.play_music(tone)
	var m := sound.play_music(tone)
	var got := [h, m, sound.playing(h), sound.playing(m), sound.set_volume(h, -6.0),
		sound.set_paused(h, true), sound.playing(h), sound.set_paused(h, false), sound.playing(h),
		sound.stop_looping(m), sound.playing(-1), sound.stop(-1), sound.card()]
	_expect(got == [0, 1, true, true, true, true, false, true, true, true, false, true, "ad"]
		and _warnings.take().is_empty(), "sound plays by handle %s" % [got])
	got = [other.stop(h), other.playing(h), sound.playing(h)]
	_expect(got == [false, false, true] and _warnings.take().size() == 2,
		"another plugin cannot use the handle %s" % [got])
	var card_made := SoundBackend.new()
	var make := func() -> SoundBackend: return card_made
	got = [sound.play(null), sound.play_music(null), sound.stop(h, -1.0), sound.fade_out(h, 0.0),
		sound.fade_out(h, 1.0, -1.0), sound.stop(99), sound.event_number(""),
		sound.add_listener(0x7fff, func(_e: Array) -> void: pass), sound.emit([5]), sound.emit([]),
		sound.add_card("", {"make": make}), sound.add_card("ad", {"make": make}), sound.add_card("x", {}),
		sound.play_effect(0, 1), sound.note_on(0, 60), sound.note_off(0, 60)]
	_expect(got == [-1, -1, false, false, false, false, -1, false, false, false, false, false, false,
		false, false, false] and _warnings.take().size() == got.size(), "sound refusals %s" % [got])
	_game.settings.set_effects(0)
	got = [sound.play(tone), sound.note_on(0, 60), sound.set_song_volume(-3.0)]
	_game.settings.set_effects(1)
	_expect(got == [-1, false, false] and _warnings.take().is_empty(), "sound's normal falses %s" % [got])
	var heard := []
	var n := sound.event_number("api_test.beep")
	got = [n == sound.event_number("api_test.beep"), n >= RaceState.SOUND_PLUGIN,
		sound.add_listener(n, func(e: Array) -> void: heard.append(e)),
		sound.add_listener(RaceState.SOUND_HIT, func(_e: Array) -> void: pass), sound.emit([n, 7]), heard,
		sound.add_card("api_test.card", {"label": "Test", "make": make}),
		_game.sounds.make("api_test.card", "") == card_made]
	_expect(got == [true, true, true, true, true, [[n, 7]], true, true], "sound events and cards %s" % [got])
	var note_card := NoteCard.new()
	_game.sound = note_card
	got = [sound.note_on(0, 60), other.note_on(0, 60), sound.note_off(0, 60), note_card.ended.duplicate(),
		other.note_off(0, 60), note_card.ended.duplicate(), sound.note_on(1, 61)]
	_expect(got == [true, true, true, [], true, [[0, 60]], true], "sound notes by owner %s" % [got])
	var song := func(wanted: Dictionary) -> Dictionary:
		wanted["stream"] = tone
		return wanted
	plugin.add_hook("menu_song", song, 0)
	_game.sounds.play_song(PackedStringArray(["a", "b", "c"]))
	got = [sound.set_song_volume(-3.0), other.set_song_volume(-3.0)]
	_game.sounds.stop_song()
	plugin.remove_hook("menu_song", song)
	_expect(got == [true, false] and _warnings.take().is_empty(), "set_song_volume: its own song only %s" % [got])
	var players: Array = [sound._players[h], sound._players[m]]
	await _off(info)
	await _host.switch(other_info, false)
	_game.sound = null
	got = [players.any(_game.sounds.alive), _game.sounds.find("api_test.card").is_empty(), note_card.ended]
	_expect(got == [false, true, [[0, 60], [1, 61]]], "switch-off stops sounds, card, notes %s" % [got])
	got = [sound.play(tone), sound.playing(h), sound.stop(h), sound.event_number("x"), sound.card(),
		sound.note_off(1, 61)]
	_expect(got == [-1, false, false, -1, "", false] and _warnings.take().size() == got.size(),
		"sound after switch-off %s" % [got])


## input: actions held through a feed, tick values, routes and the label that
## only their plugin changes; switch-off removes them and stops its rumble.
func _check_input(info: PluginInfo, other_info: PluginInfo) -> void:
	var pads := Controllers.new(_game, _game.input, _game.settings)
	for device in [5, 6]:
		pads._devices[device] = {"entry": {}, "bindings": {}, "armed": {}}
	pads.rumble_on = true
	_game.controllers = pads
	await _host.switch(info, true)
	await _host.switch(other_info, true)
	var plugin := info.plugin
	var input := plugin.input
	var other := other_info.plugin.input
	var router := _game.input
	_warnings.take()
	var revision := input.revision()
	var got := [input.add_action("api_test.honk", {"label": "Honk", "keys": ["H"], "cosmetic": true}),
		input.add_action("api_test.go", {"label": "Go"}), input.revision() > revision,
		input.spec_of("api_test.honk").keys(), Array(input.actions_in("plugin")),
		input.actions_in("").has("race_accelerate") and input.actions_in("").has("api_test.go"),
		input.add_tick_value("api_test.n", 3), input.set_tick_value("api_test.n", 9),
		router._tick_values["api_test.n"]["value"], input.set_controls_label("Test"), router.player_label(1),
		input.set_route("joy6", {"race_accelerate": "api_test.go"}), router.route_owner("joy6"),
		input.controllers(), input.controllers(0), input.controllers(1), input.controllers(2),
		input.rumble(5, 0.5, 0.5, 10.0), Input.get_joy_vibration_strength(5), input.capturing(),
		input.car_light("NOPE", 0), input.bindings() is PlayerBindings]
	var want := [true, true, true, ["label", "keys", "group", "cosmetic", "pad"], ["api_test.honk", "api_test.go"],
		true, true, true, 1, true, "Test", true, TEST_ID, [5, 6], [5], [6], [], true, Vector2(0.5, 0.5), false,
		Color.WHITE, true]
	_expect(got == want and _warnings.take().is_empty(), "input adds, reads and routes %s" % [got])
	got = [input.add_action("api_test.race", {"keys": ["Enter"], "read_in": ["race"]}),
		router.share_context("api_test.race", "menu_accept"), router.share_context("api_test.race", "race_brake"),
		router.share_context("api_test.go", "menu_accept"), input.spec_of("api_test.race")["read_in"],
		input.add_action("api_test.odd", {"cosmetic": true, "read_in": ["nowhere"]}),
		input.add_action("api_test.word", {"cosmetic": true, "read_in": "race"}),
		input.add_action("api_test.copy", {"cosmetic": true, "read_in": ["menus"], "mirrors": "api_test.race"}),
		router.share_context("api_test.odd", "menu_accept"), router.share_context("api_test.word", "menu_accept"),
		router.share_context("api_test.copy", "menu_accept"), input.spec_of("api_test.copy").has("read_in"),
		_warnings.take().size()]
	_expect(got == [true, false, true, true, PackedStringArray(["race"]), true, true, true, true, true, false, false, 3],
		"read_in narrows where an action clashes %s" % [got])
	plugin.holds = ["api_test.go", "no_such_action"]
	_host.input_frame(0.0)
	plugin.holds = []
	var kept: Object = plugin.kept_feed
	got = [plugin.fed, input.held("api_test.go"), other.held("api_test.go"),
		kept.set_held("test", "api_test.go", false), input.held("api_test.go")]
	_expect(got == [[true, false], true, true, false, true] and _warnings.take().size() == 2,
		"the feed holds only during _input_frame %s" % [got])
	got = [input.add_action("", {}), input.add_action("api_test.go"), other.add_action("api_test.go"),
		input.add_tick_value("", 2), other.add_tick_value("api_test.n", 2), input.add_tick_value("api_test.w", 0),
		input.add_tick_value("api_test.w", 33), other.set_tick_value("api_test.n", 1),
		input.set_tick_value("no_such_value", 1), other.set_controls_label("Other"), other.set_route("joy6", {}),
		input.set_route("", {"race_accelerate": ""}), input.add_tick_value("api_test.big", 32),
		input.add_tick_value("api_test.more", 28)]
	_expect(got == [false, false, false, false, false, false, false, false, false, false, false, false, true, false]
		and _warnings.take().size() == 13, "input refusals %s" % [got])
	got = [input.rumble(7, 1.0, 1.0, 1.0), input.stop_rumble(7), input.spec_of("no_such_action"),
		input.has_stick("api_test.go"), input.stick("api_test.go", 0.1)]
	_expect(got == [false, false, {}, false, 0.0] and _warnings.take().is_empty(), "input's normal falses %s" % [got])
	input.set_light(5, Color.MAGENTA)
	input.set_device_rumble(6, false)
	got = [pads._light_overrides.has(5), pads.rumble_on_for(6), input.set_route("joy6", {}), router.route_owner("joy6"),
		input.set_controls_label(""), router.player_label(1)]
	_expect(got == [true, false, true, "", true, ""], "input's lights, rumble switch, route and label let go %s" % [got])
	got = [input.set_car_rumble(5, 1, PackedStringArray(["skid"])), pads.car_rumble_owner(5),
		other.set_car_rumble(5, 0), input.set_car_rumble(5, 2), input.set_car_rumble(5, -1), pads.car_rumble_owner(5)]
	_expect(got == [true, TEST_ID, false, false, true, ""] and _warnings.take().size() == 2,
		"input rumbles a controller for a car %s" % [got])
	input.set_car_rumble(5, 1)
	input.set_route("joy6", {"race_accelerate": "api_test.go"})
	input.set_controls_label("Test")
	await _off(info)
	got = [router.has_action("api_test.go"), router.has_action("api_test.honk"), router.tick_value_owner("api_test.n"),
		router.route_owner("joy6"), router.player_label(1), pads._light_overrides.has(5), pads.rumble_on_for(6),
		Input.get_joy_vibration_strength(5), other.held("api_test.go"), pads.car_rumble_owner(5)]
	_expect(got == [false, false, "", "", "", false, true, Vector2.ZERO, false, ""],
		"switch-off removes input's parts and stops its rumble %s" % [got])
	_warnings.take()
	got = [input.add_action("late"), input.held("api_test.go"), input.controllers(), input.rumble(5, 1.0, 1.0, 1.0),
		input.car_light("NOPE", 0), kept.press("race_accelerate")]
	_expect(got == [false, false, [], false, Color.WHITE, false] and _warnings.take().size() == got.size(),
		"input after switch-off %s" % [got])
	await _host.switch(other_info, false)
	_game.controllers = null
	pads._devices.clear()
	pads.quit()


## views: each kind added once, its refusals, each place let go, and
## nothing left after switch-off; a frame comes from a view outside the tree.
func _check_views(info: PluginInfo, other_info: PluginInfo) -> void:
	_check_seat_drawings()
	await _host.switch(info, true)
	await _host.switch(other_info, true)
	var views := info.plugin.views
	var other := other_info.plugin.views
	var reg := _game.views
	var view := TrackView.new()
	view.warm_up = ShaderWarmUp.new(World3D.new())
	view.add_child(view.warm_up)
	var frame := {"root": PluginViews.new(view, _host, reg).root()}
	var picture := PackedByteArray()
	picture.resize(18)
	picture.encode_u16(0, 2)
	picture.encode_u16(2, 1)
	var image := Image.create_empty(4, 2, false, Image.FORMAT_RGBA8)
	var odd_image := Image.create_empty(3, 2, false, Image.FORMAT_RGBA8)
	var wrap := func(v: StuntsPlugin.RaceViewApi, below: Callable) -> Object: return below.call(v)
	var model := func(_info: Dictionary) -> Node3D: return Node3D.new()
	var make := func(_v: Variant = null) -> Object: return null
	var material := ShaderMaterial.new()
	var overlay := Control.new()
	var node := Node3D.new()
	var stray := Control.new()
	var not_a_root := Node3D.new()
	var warm_3d := MeshInstance3D.new()
	var warm_2d := ColorRect.new()
	var plain := Node.new()
	_warnings.take()
	var got := [views.set_view_entry("hud", wrap), views.set_view_entry("hud", wrap), reg._layers["hud"].size(),
		views.add_camera("api_test.cam", {"place": model}), views.add_pass("api_test.pass", material, 0, "race"),
		views.set_picture(picture, image), views.set_picture(picture, image), reg._pictures[hash(picture)].size(),
		views.set_element_model(1, model), views.set_terrain_model(1, model),
		views.add_overlay(frame, overlay, 2), overlay.get_parent() is Control, views.add_node(frame, node),
		node.get_parent() == frame["root"], views.warm_up(frame, warm_3d), warm_3d.get_parent() != null,
		views.warm_up(frame, warm_2d),
		views.add_shader_global("api_test_g", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0),
		views.set_shader_global("api_test_g", 2.0), views.set_race_container(make),
		views.set_dashboard_base(make), views.set_shading({"code": "//api_test"}), views.set_dashboard_place(make),
		views.set_track_surface({"code": "//api_test"}), reg.track_surface["ground"],
		views.set_track_surface({"code": "//api_test", "ground": true}), reg.track_surface["ground"],
		views.set_track_surface({"code": "//api_test", "sky": "//sky"}), reg.track_surface["sky"]]
	_expect(got == [true, true, 1, true, true, true, true, 1, true, true, true, true, true, true, true, true, true,
		true, true, true, true, true, true, true, false, true, true, true, "//sky"] and _warnings.take().is_empty(),
		"views adds each kind %s" % [got])
	var emitted := [0]
	var count := func() -> void: emitted[0] += 1
	reg.shading_changed.connect(count)
	got = [views.set_track_surface({"sky": "//sky"}), views.set_track_surface({"sky": "//sky"}), emitted[0]]
	reg.shading_changed.disconnect(count)
	var faces := TrackMesh.face_code(false, TrackMesh.FACE_CULLING)
	got.append(DrawingShading.compose(faces, {}, 0, DrawingShading.Kind.FACES, reg.track_surface) == faces)
	_expect(got == [true, true, 1, true] and _warnings.take().is_empty(),
		"a sky alone is taken once and leaves the faces plain %s" % [got])
	got = [views.set_view_entry("no_such_entry", wrap), views.add_camera("", {"place": model}),
		other.add_camera("api_test.cam", {"place": model}), other.add_camera("api_other.cam", {}),
		views.add_pass("", material), other.add_pass("api_test.pass", material),
		views.add_pass("api_test.sky", material, 0, "sky"), other.remove_pass("api_test.pass"),
		views.set_picture(PackedByteArray([1, 2]), image), views.set_picture(picture, odd_image),
		views.set_element_model(-1, model), views.set_terrain_model(999, model),
		views.add_overlay({}, stray), views.add_overlay(frame, overlay), views.add_node({"root": not_a_root}, stray),
		views.warm_up({}, stray), views.warm_up(frame, plain), views.warm_up(frame, warm_3d),
		views.add_shader_global("", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0),
		other.add_shader_global("api_test_g", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0),
		other.set_shader_global("api_test_g", 0.0), other.remove_shader_global("api_test_g"),
		other.set_race_container(make), other.set_dashboard_base(make), other.set_shading({}),
		views.set_shading({"code": 5}), views.set_shading({"code": "//api_test", "material": 1}), other.set_dashboard_place(make),
		other.set_track_surface({"code": "//other"}), other.set_track_surface({}), views.set_track_surface({"code": 5}),
		views.set_track_surface({"code": "//api_test", "ground": 1}),
		views.set_track_surface({"code": "//api_test", "sky": 1}), views.set_track_surface({"ground": false}),
		views.set_track_surface({"sky": "//sky", "ground": true})]
	_expect(got.all(func(g: bool) -> bool: return not g) and _warnings.take().size() == got.size(),
		"views refusals %s" % [got])
	var no_nodes: Array[Node3D] = []
	view.warm_up.draw(no_nodes)
	_expect(not views.warm_up(frame, stray) and _warnings.take().size() == 1,
		"views.warm_up refuses once the view has drawn its warm-up")
	got = [views.set_view_entry("hud", Callable()), reg.replaced("hud"), views.set_picture(picture, null),
		reg._pictures.has(hash(picture)), views.set_element_model(1, Callable()), views.remove_pass("api_test.pass"),
		reg.passes.size(), views.remove_shader_global("api_test_g"), reg.shader_globals.size(),
		views.set_race_container(Callable()), reg.race_container, views.set_shading({}), reg.shading,
		views.set_dashboard_place(Callable()), reg.dashboard_place, views.set_track_surface({}), reg.track_surface]
	_expect(got == [true, false, true, false, true, true, 0, true, 0, true, {}, true, {}, true, {}, true, {}],
		"views let go of each place %s" % [got])
	views.set_view_entry("hud", wrap)
	views.set_picture(picture, image)
	views.add_pass("api_test.pass", material)
	views.add_shader_global("api_test_g", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0)
	views.set_race_container(make)
	views.set_shading({"code": "//api_test"})
	views.set_track_surface({"code": "//api_test"})
	views.set_dashboard_place(make)
	await _off(info)
	got = [reg.replaced("hud"), reg.cameras.size(), reg.passes.size(), reg._pictures.has(hash(picture)),
		reg.has_models(), overlay.is_queued_for_deletion(), node.is_queued_for_deletion(), reg.shader_globals.size(),
		reg.race_container, reg.dashboard_base, reg.shading, reg.dashboard_place, reg.track_surface,
		warm_3d.is_queued_for_deletion(), warm_2d.is_queued_for_deletion()]
	_expect(got == [false, 0, 0, false, false, true, true, 0, {}, {}, {}, {}, {}, true, true],
		"switch-off removes everything views added %s" % [got])
	_warnings.take()
	got = [views.add_pass("api_test.late", material), views.add_node(frame, not_a_root),
		views.set_shading({"code": "//late"}), views.remove_pass("api_test.pass"), views.warm_up(frame, plain),
		views.set_track_surface({"code": "//late"})]
	_expect(got == [false, false, false, false, false, false] and _warnings.take().size() == got.size(),
		"views after switch-off %s" % [got])
	await _host.switch(other_info, false)
	stray.free()
	not_a_root.free()
	plain.free()
	view.free()


## The race container's RaceViewApi on a view outside the tree, before its
## race is made: its place, refusals and normal empty answers.
func _check_race_view(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var plugin := info.plugin
	var reg := _game.views
	var view := TrackView.new()
	var parent := Node.new()
	var given := []
	plugin.views.set_race_container(func(v: StuntsPlugin.RaceViewApi) -> Control:
		given.append(v)
		return null)
	plugin.input.add_action("api_test.cam", {"cosmetic": true})
	_warnings.take()
	var got := [reg.contain_race(view), given.size()]
	if given.size() != 1:
		_expect(false, "the race container gets one RaceViewApi %s" % [got])
		parent.free()
		return
	var handle: StuntsPlugin.RaceViewApi = given[0]
	got.append_array([handle.human_opponent(), handle.put_in(parent), view.get_parent() == parent, view.shares_window,
		handle.add_seat_view(parent, {"api_test.cam": "c"}), handle.camera(), handle.set_camera({}),
		handle.panel_moves_camera(), handle.set_shares_window(false), view.shares_window])
	_expect(got == [null, 1, false, true, true, true, null, {}, false, false, true, false]
		and _warnings.take().is_empty(), "a race view's place and normal answers %s" % [got])
	got = [handle.put_in(parent), handle.add_seat_view(parent, {"race_accelerate": "c"}),
		handle.add_seat_view(parent, {"api_test.cam": "x"}), handle.add_seat_view(null, {})]
	_expect(got == [false, null, null, null] and _warnings.take().size() == got.size(),
		"race view refusals %s" % [got])
	await _off(info)
	_warnings.take()
	got = [handle.human_opponent(), handle.camera()]
	_expect(got == [false, {}] and _warnings.take().size() == got.size(), "a race view after switch-off %s" % [got])
	parent.free()


## race: its calls and refusals, race code that changes the cars only through
## sim, the race_input view, and switch-off leaving no race part.
func _check_race(info: PluginInfo, other_info: PluginInfo) -> void:
	await _host.switch(info, true)
	await _host.switch(other_info, true)
	var plugin := info.plugin
	var race_api := plugin.race
	var other := other_info.plugin.race
	var seen := {}
	var kept := KeptState.new()
	var wrap := func(sim: StuntsPlugin.SimApi, car: CarSim, keys: int, original: Callable) -> void:
		original.call(car, keys)
		sim.set_grip(car.number, 128)
		sim.data_of(car.number)["tick"] = sim.tick()
	var ball_tick := func(_sim: StuntsPlugin.SimApi, entity: Dictionary) -> void: seen["ball"] = entity["kind"]
	var flag_tick := func(_sim: StuntsPlugin.SimApi, _flag: Dictionary, car: int) -> void: seen["flag"] = car
	var driver := func(view: StuntsPlugin.SimView) -> int:
		seen["driver"] = view.tick()
		return 1
	var on_reset := func(sim: StuntsPlugin.SimApi) -> void:
		seen["spawned"] = sim.spawn("api_test.ball", sim.mount_point(0, Vector3i.ZERO)).get("id", -1)
		seen["attached"] = sim.attach(0, "api_test.flag").get("id", -1)
		seen["gearbox"] = [sim.car_state(0).automatic, sim.set_automatic(0, false)]
		seen["respawns"] = [sim.car_state(0).respawns, sim.set_respawns(0, true)]
	var on_end := func(sim: StuntsPlugin.SimApi) -> void:
		var car := sim.car_state(0)
		var speed := car.speed
		car.speed = speed + 1
		seen["end"] = [car.number, sim.car_state(0).speed == speed, sim.car_state(2), sim.fps()]
	_warnings.take()
	var got := [race_api.wrap_routine("update_car_speed", wrap), race_api.add_entity_kind("api_test.ball", {"tick": ball_tick}),
		race_api.add_attachment_kind("api_test.flag", {"tick": flag_tick}), race_api.add_state(kept),
		race_api.set_opponent_driver(driver, {"text": "x"}), race_api.add_piece("ramp", {"stand_in": 1}),
		plugin.add_hook("sim_reset", on_reset, 0), plugin.add_hook("sim_tick_end", on_end, 0)]
	_expect(got.all(func(ok: bool) -> bool: return ok) and _warnings.take().is_empty(), "race adds each part %s" % [got])
	got = [race_api.wrap_routine("no_such_routine", wrap), race_api.unwrap_routine("update_car_speed", on_end),
		race_api.add_entity_kind("", {}), other.add_entity_kind("api_test.ball", {}),
		race_api.add_attachment_kind("api_test.flag", {}), race_api.add_state(kept),
		other.set_opponent_driver(driver), race_api.add_piece("", {"stand_in": 1}),
		race_api.add_piece("ramp", {"stand_in": 1}), race_api.add_piece("bad", {"stand_in": 0})]
	_expect(not got.has(true) and _warnings.take().size() == got.size(), "race refusals %s" % [got])
	_set_racing(true)
	got = [race_api.add_state(KeptState.new()), plugin.add_hook("sim_tick_end", wrap, 0)]
	_set_racing(false)
	_expect(got == [false, false] and _warnings.take().size() == 2, "race calls refused during a race %s" % [got])

	var race := _default_race(true, _host.sim.for_race(), true)
	for i in 5:
		race.step(0)
	var car := race.player
	got = [car.grip_scale, car.data_of(TEST_ID).get("tick"), seen.get("ball"), seen.get("flag"), seen.get("driver", 0) > 0,
		seen.get("gearbox"), car.automatic, seen.get("end"), _warnings.take().size()]
	_expect(got == [128, race.state.game_frame, "api_test.ball", 0, true, [true, true], false, [0, true, null, race.state.fps], 5],
		"race code changes the cars only through sim %s" % [got])
	var sim: StuntsPlugin.SimApi = race.plugins._sim_of(TEST_ID)
	got = [sim.despawn(seen["spawned"]), sim.despawn(seen["spawned"]), sim.detach(seen["attached"]),
		sim.detach(seen["attached"]), sim.held("api_test.none"), sim.tick_value("api_test.none"), sim.data_of(7),
		sim.spawn("api_test.none", Vector3i.ZERO), sim.respawn(5, {})]
	_expect(got == [true, false, true, false, false, 0, {}, {}, false] and _warnings.take().size() == 3,
		"sim answers and refusals %s" % [got])
	var kinds := sim.path().map(func(piece: Dictionary) -> String: return piece["kind"])
	got = [seen.get("respawns"), car.respawns, sim.set_respawns(0, false), sim.set_automatic(0, true),
		car.respawns, kinds.has("road"), sim.evaluation_replay()]
	race.state.eval_replay = true
	got.append(sim.evaluation_replay())
	race.state.eval_replay = false
	_expect(got == [[false, true], true, false, false, true, true, false, true] and _warnings.take().size() == 2,
		"set_respawns in sim_reset only, the pieces' kinds and the evaluation replay %s" % [got])
	car.speed = 0x2000
	car.speed2 = car.speed
	var moving := StateCopy.take(race)
	var start := car.wheels.body
	race.step(0)
	var ahead := car.wheels.body - start
	moving.restore(race)
	got = [sim.set_backwards(7, true), sim.set_backwards(0, true)]
	race.step(0)
	var back := car.wheels.body - start
	var flat_ahead := Vector2(ahead.x, ahead.z)
	got.append_array([flat_ahead.length() > 0.0, flat_ahead.dot(Vector2(back.x, back.z)) < 0.0])
	# alone, so only this car's speed can reach the top speed
	var alone := _default_race(false, _host.sim.for_race())
	alone.player.speed = 0x2000
	alone.player.speed2 = alone.player.speed
	var rolling := StateCopy.take(alone)
	var tops := []
	for backwards: bool in [false, true]:
		rolling.restore(alone)
		alone.player.backwards = backwards
		var before := alone.state.top_speed
		alone.step(0)
		tops.append(alone.state.top_speed > before)
	got.append(tops)
	var computer := _default_race(true, _host.sim.for_race())
	got.append(computer.plugins._sim_of(TEST_ID).set_backwards(1, true))
	# one warning a tick (on_end's write to a read-only SimCar), one refusal
	_expect(got == [false, true, true, true, [true, false], false] and _warnings.take().size() == 5,
		"set_backwards moves the car against its heading, out of the top speed, false for no car %s" % [got])
	var both_ways := func(run: Callable) -> Array:
		var out := []
		for backwards: bool in [false, true]:
			moving.restore(race)
			car.backwards = backwards
			out.append(run.call())
		return out
	var slope: Array = both_ways.call(func() -> int:
		car.pseudo_gravity = 0x40
		car.update_speed(0)
		return car.speed)
	var impact: Array = both_ways.call(func() -> bool:
		race.opponent.heading_units = car.heading_units
		race.opponent.speed2 = car.speed2
		return car._car_car_speed_adjust(race.opponent))
	var slide: Array = both_ways.call(func() -> int:
		car.speed = 0xF000
		car.speed2 = car.speed
		car.steering_angle = 0xF0
		car.wheel_angle36 = 0
		car.angle_z = 0
		car._update_grip()
		return car.wheel_angle36)
	var fall: Array = both_ways.call(func() -> Array:
		car.wheels.body.y += 0x2000
		car.wheels.move()
		return car.wheel_fall.duplicate())
	got = [slope[0] > slope[1], impact, slide[0] != 0 and signi(slide[0]) == -signi(slide[1]),
		fall[0][0] > fall[0][2] and fall[1][2] > fall[1][0]]
	_expect(got == [true, [false, true], true, true],
		"backwards the slope pulls the other way, impacts use travel, slides mirror, the rear falls first %s" % [got])
	moving.restore(race)
	var top_gear := car.car.num_gears
	got = [sim.shift_gear(0, top_gear + 1), sim.shift_gear(7, 1), sim.shift_gear(0, top_gear),
		car.current_gear == top_gear, car.changing_gear, car.knob_target == car.car.knob_points[top_gear]]
	_expect(got == [false, false, true, true, true, true] and _warnings.take().size() == 1,
		"shift_gear moves the knob, refuses a gear past the top, false for no car %s" % [got])
	race.place(Vector3.ZERO, 0.0)
	got = [seen["gearbox"], car.automatic, seen["respawns"], car.respawns, car.backwards]
	_expect(got == [[true, true], false, [false, true], true, false],
		"a reset gives back the gearbox, the crash wait and the travel before sim_reset %s" % [got])

	plugin.input.add_action("api_test.go")
	var heard := []
	var on_input := func(keys: int, view: StuntsPlugin.SimView) -> int:
		heard.append([view.tick(), view.held("api_test.go"), view is StuntsPlugin.SimApi])
		return keys | 1
	plugin.add_hook("race_input", on_input, 0)
	got = [_game.input.tick_input(0, race), heard]
	_expect(got == [1, [[race.state.game_frame, false, false]]], "race_input gets keys and a SimView %s" % [got])
	race = null
	sim = null
	await _off(info)
	await _off(other_info)
	_expect(_host.sim.for_race() == null and _host.track.pieces.is_empty(), "switch-off removes every race part")


## rewind_by and drive_on answer -1 and false quietly with no drive; a
## rewind still held at switch-off drives on; after it, both warn.
func _check_rewind(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var race_api := info.plugin.race
	var test_game := _game as TestGame
	_warnings.take()
	var got := [race_api.rewind_by(5), race_api.drive_on()]
	_set_racing(true)
	got.append_array([race_api.rewind_by(0), race_api.rewind_by(30), race_api.rewind_by(4), test_game.held])
	got.append_array([race_api.drive_on(), race_api.drive_on(), race_api.rewind_by(4)])
	await _host.switch(info, false)
	got.append(test_game.held)
	got.append_array([race_api.rewind_by(4), race_api.drive_on()])
	_set_racing(false)
	_expect(got == [-1, false, 10, 0, 6, 6, true, false, 6, -1, -1, false] and _warnings.take().size() == 2,
		"rewind_by and drive_on, switch-off drives on %s" % [got])


## The menus object that menus_ready passes: entries on each menu, screen
## layers in order, the main menu's places; switch-off takes out its things.
func _check_menus(info: PluginInfo, other_info: PluginInfo) -> void:
	var screen := MenuScreen.new()
	var reg := Menus.new(screen, _game)
	_host.menus = reg
	await _host.switch(info, true)
	await _host.switch(other_info, true)
	var menus: StuntsPlugin.MenusApi = info.plugin.kept_menus
	var other: StuntsPlugin.MenusApi = other_info.plugin.kept_menus
	var acting := func() -> String: return PluginHost.acting
	var screen_of := func() -> Variant: return ["base"]
	var test_layer := func(below: Callable) -> Variant: return below.call() + ["test"]
	var other_layer := func(below: Callable) -> Variant: return below.call() + ["other"]
	var picture := func() -> StuntsSprite: return null
	var area := {"x1": 0, "x2": 9, "y1": 0, "y2": 9}
	_warnings.take()
	var got := [menus.add_entry("options", "api_test.opt", {"label": acting}, "done"),
		reg.options_buttons[-2]["id"], menus.add_entry("extras", "api_test.extra", {"label": acting}),
		menus.add_entry("controls", "api_test.ctl", {"label": "x", "seat": 0}),
		menus.add_entry("display", "api_test.disp", {"label": "x"}), reg.entry_call(reg.extras[0], "label"),
		menus.add_main_button("api_test.page", screen_of, area), menus.set_screen("api_test.page", test_layer),
		other.set_screen("api_test.page", other_layer), menus.set_screen("api_test.page", test_layer),
		reg._screen_maker("api_test.page").call(), reg._screen_owner("api_test.page"),
		menus.set_screen("track", test_layer), menus.set_main_picture(picture),
		menus.set_main_areas([area] as Array[Dictionary]), reg._menu_areas().size(),
		menus.race_setup().keys() == StuntsPlugin.MenusApi.SETUP_KEYS, menus.shown_car(1)]
	_expect(got == [true, "api_test.opt", true, true, true, TEST_ID, true, true, true, true,
		["base", "test", "other"], OTHER_ID, true, true, true, 6, true, {}] and _warnings.take().is_empty(),
		"menus adds each kind %s" % [got])
	got = [menus.add_entry("nope", "api_test.x", {}), menus.add_entry("extras", "", {}),
		other.add_entry("controls", "api_test.extra", {}), other.set_main_picture(picture),
		other.set_main_areas([] as Array[Dictionary]), menus.add_main_button("", screen_of, area),
		menus.add_main_button("car", screen_of, area), other.add_main_button("api_test.page", screen_of, area),
		menus.set_screen("no_such_screen", test_layer), await menus.show_message("hi")]
	_expect(got.all(func(g: bool) -> bool: return not g) and _warnings.take().size() == got.size(),
		"menus refusals %s" % [got])
	got = [await menus.ask("t", PackedStringArray(["a"])), _warnings.take().size(),
		StuntsPlugin.MenusApi._ask_box("Pick]", PackedStringArray(["A", "", "B[", "C"]), PackedInt32Array([3]), 2),
		StuntsPlugin.MenusApi._message_text("a\nb@")]
	_expect(got == [-1, 0, {"text": "Pick]}[A]}[B][C]", "greyed": [0, 0, 1], "initial": 1, "choices": [0, 2, 3]},
		"a]b]"], "menus ask outside the menus, and the dialog text %s" % [got])
	got = [menus.set_main_picture(Callable()), reg.main_picture, menus.set_main_areas([] as Array[Dictionary]),
		reg.main_areas, menus.set_screen("track", Callable()), reg.screen_layers.has("track")]
	_expect(got == [true, {}, true, {}, true, false], "menus let go of each place %s" % [got])
	menus.set_main_picture(picture)
	menus.set_main_areas([area] as Array[Dictionary])
	menus.set_screen("track", test_layer)
	await _off(info)
	var owned := func(e: Dictionary) -> bool: return e.get("owner", "") == TEST_ID
	got = [reg.options_buttons.any(owned), reg.extras.any(owned), reg.controls.any(owned),
		reg.display_options.any(owned), reg.main_buttons.size(), reg.screen_layers.has("track"),
		reg._screen_owner("api_test.page"), reg.main_picture, reg.main_areas]
	_expect(got == [false, false, false, false, 0, false, OTHER_ID, {}, {}],
		"switch-off removes everything menus added %s" % [got])
	_warnings.take()
	got = [menus.add_entry("extras", "api_test.late", {}), menus.race_setup(), await menus.show_message("late")]
	_expect(got == [false, {}, false] and _warnings.take().size() == got.size(), "menus after switch-off %s" % [got])
	await _host.switch(other_info, false)
	_host.menus = null
	screen.free()


## files by name in both folders; each bad name is refused with one warning,
## and the data folder stays after switch-off.
func _check_files(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var plugin := info.plugin
	var files := plugin.files
	var data := StuntsPlugin.FilesApi.DATA
	_warnings.take()
	var sprite := files.load_sprite("pic.png", StuntsPlugin.FilesApi.OWN, 3, 4)
	var scene := files.load_scene("scene.glb")
	var script := files.load_script("helper.gd")
	var got := [files.has("a.txt"), files.has("sub/b.txt"), files.has("sub"), files.has("none.txt"),
		files.read_text("a.txt"), files.read_text("sub/b.txt"), files.read_bytes("a.txt").size(),
		Array(files.list()).has("pic.png"), Array(files.list("sub")), Array(files.list("none")),
		files.load_image("pic.png").get_size(), [sprite.width, sprite.height],
		files.load_sound("beep.wav") is AudioStreamWAV, scene is Node3D, script.new().answer(),
		files.has("a.txt", data), Array(files.list("", data))]
	if scene != null:
		scene.free()
	var want := [true, true, false, false, "text a", "text b", 6, true, ["b.txt"], [],
		Vector2i(2, 3), [2, 3], true, true, 42, false, []]
	_expect(got == want and _warnings.take().is_empty(), "files reads and loads by name %s" % [got])
	got = [files.write_text("w.txt", "written"), files.make_folder("deep"), files.make_folder("deep"),
		files.write_bytes("deep/x.bin", PackedByteArray([1, 2])), files.write_text("missing/y.txt", "no"),
		files.read_text("w.txt", data), files.read_bytes("deep/x.bin", data), files.has("w.txt"),
		Array(files.list("", data)), files.make_folder("")]
	want = [true, true, true, true, false, "written", PackedByteArray([1, 2]), false, ["w.txt"], true]
	_expect(got == want and _warnings.take().size() == 1, "files writes to the data folder %s" % [got])
	var bad := ["../main.gd", "/etc/passwd", "res://main.gd", "user://x", "C:x", "a\\b", "sub/../a.txt", "./a.txt", ""]
	var refused := 0
	var warned := 0
	for name: String in bad:
		var answers := [files.has(name), files.read_bytes(name).is_empty(), files.read_text(name),
			files.load_image(name), files.load_sound(name), files.load_scene(name), files.write_text(name, "x")]
		if answers == [false, true, "", null, null, null, false]:
			refused += 1
		warned += 1 if _warnings.take().size() == answers.size() else 0
	_expect(refused == bad.size() and warned == bad.size(),
		"files refuses bad names, one warning each: %d and %d of %d" % [refused, warned, bad.size()])
	var big_path := _host.data_dir(TEST_ID, false).path_join("big.ogg")
	var big := FileAccess.open(big_path, FileAccess.WRITE)
	big.seek(StuntsPlugin.FilesApi.MAX_SOUND_BYTES)
	big.store_8(0)
	big.close()
	var big_sound := files.load_sound("big.ogg", data)
	DirAccess.remove_absolute(big_path)
	_expect(big_sound == null and _warnings.take().size() == 1,
		"files refuses a sound over MAX_SOUND_BYTES with one warning")
	var zero_path := _host.data_dir(TEST_ID, false).path_join("zero.bin")
	DirAccess.open(zero_path.get_base_dir()).create_link("/dev/zero", zero_path)
	var zero_size := files.read_bytes("zero.bin", data).size()
	DirAccess.remove_absolute(zero_path)
	_expect(zero_size == 0 and _warnings.take().size() == 1,
		"files refuses a link to /dev/zero, which is no regular file, with one warning")
	var music := StuntsPlugin.FilesApi.MUSIC
	got = [files.has("zz_none.ogg", music), files.load_sound("zz_none.ogg", music),
		files.load_sound("../a.ogg", music), files.list("..", music).is_empty()]
	_expect(got == [false, null, null, true] and _warnings.take().size() == 3,
		"files reads the music folder by name and refuses as elsewhere %s" % [got])
	got = [files.read_bytes("a.ogg", music).is_empty(), files.read_text("a.ogg", music),
		files.load_image("a.png", music), files.load_sprite("a.png", music), files.load_scene("a.glb", music)]
	_expect(got == [true, "", null, null, null] and _warnings.take().size() == got.size(),
		"files refuses MUSIC for every call but has, list and load_sound %s" % [got])
	got = [files.read_bytes("none.txt").is_empty(), files.load_image("a.txt"), files.load_script("a.txt"),
		files.list("..").is_empty()]
	_expect(got == [true, null, null, true] and _warnings.take().size() == 4,
		"files refuses a missing file, a non-picture, a non-script and a bad folder %s" % [got])
	plugin.files = null
	_expect(plugin.files == files and _warnings.take().size() == 1, "assigning a group warns and keeps it")
	var data_dir := _host.data_dir(TEST_ID, false)
	await _off(info)
	got = [files.has("a.txt"), files.read_text("a.txt"), files.list(), files.load_image("pic.png"),
		files.write_text("late.txt", "x"), files.make_folder("late")]
	_expect(got == [false, "", PackedStringArray(), null, false, false] and _warnings.take().size() == got.size(),
		"files after switch-off %s" % [got])
	_expect(data_dir != "" and FileAccess.file_exists(data_dir.path_join("w.txt")),
		"the data folder stays after switch-off")


## game_files above the original's: files, chunks, a copied car, a recolor and
## colors; switch-off and fail take them out.
func _check_game_files(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var plugin := info.plugin
	var game_files := plugin.game_files
	var dir := _game.data_dir()
	_warnings.take()
	var got := [game_files.add_file("ZZTEST.BIN", PackedByteArray([7])), game_files.read_bytes("zztest.bin"),
		game_files.add_chunk("ZZRES.RES", "abcd", PackedByteArray([1])),
		game_files.load_res("ZZRES.RES").chunks.get("abcd"), game_files.read_bytes("NONE.BIN"),
		game_files.load_res("NONE.RES"), game_files.add_file("EMPTY.BIN", PackedByteArray())]
	var want := [true, PackedByteArray([7]), true, PackedByteArray([1]), PackedByteArray(), null, true]
	_expect(got == want and _warnings.take().is_empty(), "game_files adds and reads by name %s" % [got])
	var copied := game_files.copy_car("zzca", "COUN", {"name": "Test car"})
	var car: Dictionary = {}
	for c in game_files.cars():
		if c["id"] == "ZZCA":
			car = c
	var color := game_files.add_colors([Color.RED, Color.BLUE])
	got = [copied, car.get("name"), car.get("source"), car.get("plugin"), game_files.recolor_car("ZZCA", {1: 2}) >= 0,
		color >= CarPaint.FIRST_NEW]
	_expect(got == [true, "Test car", "plugin", TEST_ID, true, true] and _warnings.take().is_empty(),
		"game_files copies a car, recolors it and adds colors %s" % [got])
	got = [game_files.add_file("../X.BIN", PackedByteArray()), game_files.add_file("cars/X.BIN", PackedByteArray()),
		game_files.read_bytes("C:X.BIN"), game_files.load_res("a\\b"), game_files.add_chunk("X.RES", "abc", PackedByteArray()),
		game_files.add_chunk("X.RES", "abcé", PackedByteArray()), game_files.copy_car("ZZCA", "COUN"),
		game_files.copy_car("../X", "COUN"), game_files.copy_car("ZZCB", "NONE"), game_files.recolor_car("NONE", {}),
		game_files.recolor_car("ZZCA", {}, "no_part"), game_files.add_colors([]), game_files.load_res("ZZTEST.BIN")]
	want = [false, false, PackedByteArray(), null, false, false, false, false, false, -1, -1, -1, null]
	_expect(got == want and _warnings.take().size() == got.size(), "game_files refusals, one warning each %s" % [got])
	await _off(info)
	got = [GameFiles.exists(dir.path_join("ZZTEST.BIN")), GameFiles.exists(dir.path_join("CARZZCA.RES")),
		ShapeMesh.plugin_colors.has(color), game_files.read_bytes("ZZTEST.BIN"), game_files.cars().is_empty()]
	_expect(got == [false, false, false, PackedByteArray(), true] and _warnings.take().size() == 2,
		"game_files after switch-off %s" % [got])
	await _host.switch(info, true)
	info.plugin.game_files.add_file("ZZTEST.BIN", PackedByteArray([7]))
	info.plugin.fail("a test")
	_expect(not GameFiles.exists(dir.path_join("ZZTEST.BIN")), "fail takes out the game files layers")
	await _host.switch(info, false)


## DrawingShading.compose through every drawing template: with no stage the
## template comes back as it was, with one each marker is replaced once.
func _check_shading_markers() -> void:
	var stretch: String = ShapeMesh.H_STRETCH
	var bias := str(ShapeMesh.LAYER_DEPTH_BIAS)
	var push := str(ShapeMesh.LAYER_DEPTH_PUSH)
	var track_bias := str(TrackMesh.LAYER_DEPTH_BIAS)
	var track_push := str(TrackMesh.LAYER_DEPTH_PUSH)
	var track_line: String = TrackMesh.LINE_SHADER_CODE.replace("LINE_PUSH", track_push).replace("LINE_BIAS", track_bias) % [stretch, stretch, stretch]
	var shape_line: String = ShapeMesh.LINE_SHADER_CODE.replace("LINE_BIAS", bias) % [stretch, stretch, stretch]
	var templates := {
		"track faces": [TrackMesh.SHADER_CODE % ["", track_push, track_bias, stretch, ""], DrawingShading.Kind.FACES],
		"track hatch": [TrackMesh.SHADER_CODE % [TrackMesh.HATCH_UNIFORM, track_push, track_bias, stretch, TrackMesh.HATCH_CODE], DrawingShading.Kind.HATCHED],
		"track lines": [track_line, DrawingShading.Kind.LINES],
		"shape faces": [ShapeMesh.SHADER_CODE % [push, bias, stretch, ""], DrawingShading.Kind.SHAPES],
		"shape decals": [ShapeMesh.decal_shader_code(), DrawingShading.Kind.DECALS],
		"shape lines": [shape_line, DrawingShading.Kind.LINES],
		"shape spheres": [ShapeMesh.SPHERE_SHADER_CODE % [bias, stretch], DrawingShading.Kind.SPHERES],
	}
	var stage := {"code": "//STAGE_CODE"}
	for name: String in templates:
		var code: String = templates[name][0]
		var kind: int = templates[name][1]
		var one := true
		for marker: String in [DrawingShading.DECLARE, DrawingShading.VERTEX, DrawingShading.DEPTH, DrawingShading.END]:
			one = one and code.count(marker) == 1
		var out := DrawingShading.compose(code, stage, 1, kind)
		var replaced := not out.contains("//SHADE_") and out.count("//STAGE_CODE") == 1 and out.count("#define STAGE_SEAT 1") == 1 \
				and out.count("shade_world = ") == 1 and out.count("stage_depth(") == 1 and out.count("stage_shade(") == 1
		_expect(one and replaced and DrawingShading.compose(code, {}, 1, kind) == code, "shading markers: %s" % name)


## DrawingShading.compose for a stage with `material`: its call per kind of
## drawing, the material varying declared once, and a plain stage as before.
func _check_material_compose() -> void:
	var stretch: String = ShapeMesh.H_STRETCH
	var faces := TrackMesh.face_code(true, TrackMesh.FACE_CULLING)
	var lines: String = TrackMesh.LINE_SHADER_CODE.replace("LINE_PUSH", str(TrackMesh.LAYER_DEPTH_PUSH)).replace("LINE_BIAS", str(TrackMesh.LAYER_DEPTH_BIAS)) % [stretch, stretch, stretch]
	var shapes := ShapeMesh.SHADER_CODE % [str(ShapeMesh.LAYER_DEPTH_PUSH), str(ShapeMesh.LAYER_DEPTH_BIAS), stretch, ""]
	var spheres: String = ShapeMesh.SPHERE_SHADER_CODE % [str(ShapeMesh.LAYER_DEPTH_BIAS), stretch]
	var stage := {"code": "//STAGE_CODE", "material": true}
	var plain := {"code": "//STAGE_CODE"}
	var surface := {"code": "//SURFACE_CODE"}
	var track := DrawingShading.compose(faces, stage, 0, DrawingShading.Kind.FACES)
	var track_surfaced := DrawingShading.compose(faces, stage, 0, DrawingShading.Kind.FACES, surface)
	var shape := DrawingShading.compose(shapes, stage, 0, DrawingShading.Kind.SHAPES)
	var line := DrawingShading.compose(lines, stage, 0, DrawingShading.Kind.LINES)
	var sphere := DrawingShading.compose(spheres, stage, 0, DrawingShading.Kind.SPHERES)
	var call := "stage_shade(ALBEDO, shade_world, facing, %s, shade_eye);"
	var got := [track.contains(call % "shade_material") and track.count("varying flat int shade_material;") == 1
			and track.count("shade_material = int(") == 1 and track.count("shade_part") == 0,
		track_surfaced.count("varying flat int shade_material;") == 1 and track_surfaced.count("shade_material = int(") == 1
			and track_surfaced.count("varying flat int shade_part;") == 1,
		shape.contains(call % "-1") and shape.count("shade_material") == 0,
		line.contains(call % "-1") and sphere.contains(call % "-1"),
		DrawingShading.compose(faces, plain, 0).contains("stage_shade(ALBEDO, shade_world, facing);")
			and DrawingShading.compose(faces, plain, 0).count("shade_material") == 0]
	_expect(got.all(func(g: bool) -> bool: return g), "material compose %s" % [got])


## A seat view hands plugins its leader's track_drawings array.
func _check_seat_drawings() -> void:
	var lead := TrackView.new()
	var seated := TrackView.new()
	seated.leader = lead
	lead.plugin_views = PluginViews.new(lead, _host, _game.views)
	seated.plugin_views = PluginViews.new(seated, _host, _game.views)
	lead.plugin_views._track_drawings.append({})
	_expect(is_same(seated.plugin_views.track_drawings(), lead.plugin_views.track_drawings()),
		"a seat view's track_drawings is its leader's array")
	lead.free()
	seated.free()


## DrawingShading.compose for a surface and a stage: each alone, both, and
## neither; only faces take a surface, and a depth camera never runs it.
func _check_surface_compose() -> void:
	var stretch: String = ShapeMesh.H_STRETCH
	var faces := TrackMesh.face_code(false, TrackMesh.FACE_CULLING)
	var hatched := TrackMesh.face_code(true, TrackMesh.FACE_CULLING)
	var lines: String = TrackMesh.LINE_SHADER_CODE.replace("LINE_PUSH", str(TrackMesh.LAYER_DEPTH_PUSH)).replace("LINE_BIAS", str(TrackMesh.LAYER_DEPTH_BIAS)) % [stretch, stretch, stretch]
	var stage := {"code": "//STAGE_CODE\nvec3 stage_shade(vec3 c, vec3 w, vec3 f) { return c; }\nvec3 stage_depth(vec3 w) { return w; }"}
	var surface := {"code": "//SURFACE_CODE\nvec3 surface_shade(vec3 c, int m, int p, vec3 w, vec3 f, vec3 e) { return c; }"}
	var both := DrawingShading.compose(faces, stage, 2, DrawingShading.Kind.FACES, surface)
	var stage_only := DrawingShading.compose(faces, stage, 2)
	var surface_only := DrawingShading.compose(faces, {}, 2, DrawingShading.Kind.FACES, surface)
	var lines_surfaced := DrawingShading.compose(lines, {}, 2, DrawingShading.Kind.LINES, surface)
	var got := [DrawingShading.compose(faces, {}, 2, DrawingShading.Kind.FACES, {}) == faces,
		both.count("= surface_shade(") == 1 and both.count("= stage_shade(") == 1 and both.count("#define STAGE_SEAT 2") == 1,
		both.find("= stage_shade(") < both.find("= surface_shade("), both.count("vec3 facing") == 1,
		both.count("//SURFACE_CODE") == 1 and both.count("#define PART_FENCE") == 1,
		stage_only.count("surface_shade") == 0 and stage_only.count("= stage_depth(") == 1,
		surface_only.count("= surface_shade(") == 1 and surface_only.count("= stage_") == 0 and surface_only.count("vec3 facing") == 1,
		surface_only.count("#define STAGE_SEAT 2") == 1 and surface_only.count("= stage_depth") == 0,
		lines_surfaced == lines,
		DrawingShading.compose(hatched, {}, 2, DrawingShading.Kind.HATCHED, surface) == hatched,
		DrawingShading.compose(hatched, stage, 2, DrawingShading.Kind.HATCHED, surface) == DrawingShading.compose(hatched, stage, 2, DrawingShading.Kind.HATCHED)]
	_expect(got.all(func(g: bool) -> bool: return g), "surface compose %s" % [got])
	var shape_script: Script = ShapeMesh
	var shapes := ShapeMesh.SHADER_CODE % [str(ShapeMesh.LAYER_DEPTH_PUSH), str(ShapeMesh.LAYER_DEPTH_BIAS), stretch, ""]
	_expect(DrawingShading.compose(shapes, {}, 2, DrawingShading.Kind.SHAPES, {}) == shapes
			and shape_script.get_script_method_list().all(func(m: Dictionary) -> bool: return m.name != "set_shading" or m.args.size() == 2),
		"surface compose: a ShapeMesh takes no surface")
	var materials := DrawingShading.Materials.new()
	var material := ShaderMaterial.new()
	materials.keep(material, faces)
	var before := material.shader
	materials.set_shading({}, surface, 0)
	var surfaced := material.shader != before and material.shader.code.contains("= surface_shade(")
	materials.set_shading({}, {}, 0)
	_expect(surfaced and material.shader == before, "surface: set and let go recompile the materials")


## race_option_problem names options of a plugin the replay lacks, and nothing
## for options and plugins that match.
func _check_option_problem() -> void:
	_expect(_host.race_option_problem({"nope": {"k": 1}}, {}) == PackedStringArray(["nope: options, not in it"]), "option problem: options without their plugin")
	_expect(_host.race_option_problem({}, {"nope": "1"}).is_empty(), "option problem: a plugin that is not loaded")
	_expect(_host.race_option_problem({}, {}).is_empty(), "option problem: none")


## A drive recorded in Race, written as a .RPL, read back and replayed in a
## fresh race ends where the drive ended.
func _check_replay_round_trip() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	var drive := _default_race()
	if track == null or drive == null:
		_expect(false, "replay round trip: no DEFAULT.TRK in STUNTS_DIR")
		return
	var ticks := 300
	for t in ticks:
		var input := CarSim.INPUT_ACCELERATE | (CarSim.INPUT_STEER_LEFT if t >= 150 else 0)
		drive.record(input)
		drive.step(input)
	var path := "user://round_trip.RPL"
	var err := ReplayFile.write_file(path, {"car": "COUN", "track": "DEFAULT"}, track, drive.rpl, drive.state.fps, ticks)
	var read := ReplayFile.load_file(path)
	DirAccess.remove_absolute(path)
	if err != OK or read == null:
		_expect(false, "replay round trip: the file does not write and read (%s)" % err)
		return
	_expect(read.inputs == drive.rpl and read.frames == ticks and read.fps == drive.state.fps and read.player_car == "COUN" and read.track_name == "DEFAULT", "replay round trip: the file holds the drive")
	var again := _default_race()
	again.state.replaying = true
	again.rpl = read.inputs
	for t in read.frames:
		again.step_replay()
	var same := again.state.game_frame == drive.state.game_frame and again.player.position == drive.player.position \
			and again.player.speed == drive.player.speed and again.player.heading_units == drive.player.heading_units
	_expect(same and drive.player.speed > 0, "replay round trip: the replay ends where the drive ended")


## A StateCopy put back makes the next ticks the same ticks again.
func _check_state_copy() -> void:
	var race := _default_race()
	if race == null:
		_expect(false, "state copy: no DEFAULT.TRK in STUNTS_DIR")
		return
	for t in 100:
		race.step(CarSim.INPUT_ACCELERATE)
	var copy := StateCopy.take(race)
	var ends := []
	for round in 2:
		for t in 60:
			race.step(CarSim.INPUT_ACCELERATE | CarSim.INPUT_STEER_RIGHT)
		ends.append([race.state.game_frame, race.player.position, race.player.speed, race.player.heading_units])
		copy.restore(race)
	_expect(ends[0] == ends[1] and ends[0][0] == 160 and ends[0][2] > 0, "state copy: a restored race repeats its ticks: %s" % [ends])


## With RewindCopies a rewind runs no tick twice, and the race driven on from it
## is the race that never rewound.
func _check_rewind_copies() -> void:
	var race := _default_race()
	var straight := _default_race()
	if race == null or straight == null:
		_expect(false, "rewind copies: no DEFAULT.TRK in STUNTS_DIR")
		return
	var input := func(tick: int) -> int:
		return CarSim.INPUT_ACCELERATE | (CarSim.INPUT_STEER_RIGHT if tick % 50 > 30 else 0)
	race.rewind_copies = RewindCopies.new()
	for tick in 150:
		race.record(input.call(tick))
		race.step(input.call(tick))
	race.state.replaying = true
	race.rewind_copies.begin_rewind()
	var ran := 0
	for tick in range(149, 89, -1):
		race.restore_gamestate(tick, Callable())
		while race.state.game_frame < tick:
			race.step_replay()
			ran += 1
	race.rewind_copies.end_rewind()
	race.state.replaying = false
	# the last second runs from its start, tick 80
	_expect(ran > 0 and ran <= 149 - 80, "rewind copies: back from 149 to 90 ran %d ticks" % ran)
	for tick in range(90, 200):
		race.step(input.call(tick))
	for tick in 200:
		straight.step(input.call(tick))
	var ends := [race, straight].map(func(r: Race) -> Array:
		return [r.state.game_frame, r.player.position, r.player.speed, r.player.heading_units, r.state.residue_grip, r.state.residue_plane])
	_expect(ends[0] == ends[1] and ends[0][2] > 0, "rewind copies: driving on matches a straight drive: %s" % [ends])


## A plugin from outside the game starts off and asks first, whatever its
## default_on; one in the --plugins-dir folder follows default_on.
func _check_outside_start() -> void:
	var temp := DirAccess.create_temp("stunts_outside_plugin")
	var base := temp.get_current_dir()
	DirAccess.make_dir_absolute(base.path_join("api_outside"))
	var cfg := FileAccess.open(base.path_join("api_outside/plugin.cfg"), FileAccess.WRITE)
	cfg.store_string("[plugin]\nid=\"api_outside\"\nversion=\"1.0\"\napi=1\nentry=\"main.gd\"\ndefault_on=true\n")
	cfg.close()
	var settings := GameSettings.new()
	settings.path = ""
	var plain := PluginHost.new(_game, settings)
	plain.discover(PackedStringArray([base]))
	var outside := plain.info_of("api_outside")
	var own := plain.found.filter(func(i: PluginInfo) -> bool: return i.is_default)
	var seen := [plain.is_enabled("api_outside"), plain.asks_first(outside),
		own.all(func(i: PluginInfo) -> bool: return i.agreed and not plain.asks_first(i))]
	_expect(seen == [false, true, true], "an outside plugin starts off and asks first; the game's own do not: %s" % [seen])
	var flagged := PluginHost.new(_game, GameSettings.new())
	flagged.settings.path = ""
	flagged.discover(PackedStringArray([base]), true)
	seen = [flagged.is_enabled("api_outside"), flagged.asks_first(flagged.info_of("api_outside"))]
	_expect(seen == [true, false], "a --plugins-dir plugin follows default_on and does not ask: %s" % [seen])
	plain.agree_to_outside()
	_expect(not plain.asks_first(outside), "once the player agrees, no outside plugin asks again")


## Device checks: none runs for an outside plugin before the player agrees; a
## "no" or a broken check hides a plugin, and takes out or skips one that is on.
func _check_device_check() -> void:
	var temp := DirAccess.create_temp("stunts_device_check")
	var base := temp.get_current_dir()
	var checks := {"api_check_no": ["no.gd", "extends RefCounted\nfunc _init(done: Callable) -> void:\n\tdone.call(\"no device\")\n", false],
		"api_check_late": ["late.gd", "extends RefCounted\nvar done: Callable\nfunc _init(d: Callable) -> void:\n\tdone = d\n", true],
		"api_check_bad": ["late.txt", "", false],
		"api_check_on": ["no.gd", "extends RefCounted\nfunc _init(done: Callable) -> void:\n\tdone.call(\"no device\")\n", true],
		"api_check_gone": ["missing.gd", null, false],
		"api_check_number": ["number.gd", "extends RefCounted\nfunc _init(done: Callable) -> void:\n\tdone.call(1)\n", false]}
	for id: String in checks:
		DirAccess.make_dir_absolute(base.path_join(id))
		FileAccess.open(base.path_join(id).path_join("plugin.cfg"), FileAccess.WRITE).store_string(
			"[plugin]\nid=\"%s\"\napi=1\nentry=\"main.gd\"\ndevice_check=\"%s\"\ndefault_on=%s\n" % [id, checks[id][0], checks[id][2]])
		FileAccess.open(base.path_join(id).path_join("main.gd"), FileAccess.WRITE).store_string("extends StuntsPlugin\n")
		if checks[id][1] != null:
			FileAccess.open(base.path_join(id).path_join(checks[id][0]), FileAccess.WRITE).store_string(checks[id][1])
	var plain := PluginHost.new(_game, GameSettings.new())
	plain.settings.path = ""
	plain.discover(PackedStringArray([base]))
	var no := plain.info_of("api_check_no")
	_expect(not plain._checks_started.has("api_check_no") and no in plain.listed(), "no outside device check runs before the player agrees")
	_expect(not plain.info_of("api_check_bad").problem.is_empty(), "a device_check that is not .gd is a problem")
	_warnings.take()
	plain.agree_to_outside()
	var broken := ["api_check_gone", "api_check_number"].filter(func(id: String) -> bool:
		return plain.info_of(id).unavailable and not plain.info_of(id) in plain.listed())
	var warned := _warnings.take().size()
	_expect(broken.size() == 2 and warned == 2,
		"a missing or non-String check is a no and warns: %s, %d warnings" % [broken, warned])
	var late := plain.info_of("api_check_late")
	_expect(no.unavailable and not no in plain.listed() and late in plain.listed() and plain._running_checks.has("api_check_late"),
		"once agreed: a \"no\" hides the off plugin; a late check waits")
	var check: RefCounted = plain._running_checks["api_check_late"]
	check.done.call("")
	check.done.call("ignored")
	_expect(not late.unavailable and late in plain.listed(), "\"\" keeps the plugin listed; a second answer is ignored")
	var flagged := PluginHost.new(_game, GameSettings.new())
	flagged.settings.path = ""
	flagged.discover(PackedStringArray([base]), true)
	for info in flagged.found:
		if info.is_default:
			flagged.settings.set_plugin_enabled(info.id, false)
	flagged.load_enabled()
	var on := flagged.info_of("api_check_on")
	_expect(on.unavailable and on.plugin == null and not on in flagged.loaded,
		"a plugin that is on but answered no at once never loads")
	late = flagged.info_of("api_check_late")
	var loaded_first := late in flagged.loaded
	flagged._running_checks["api_check_late"].done.call("a late no")
	_expect(loaded_first and not late in flagged.loaded and late.unavailable and not late in flagged.listed(),
		"a late \"no\" takes out a loaded plugin")
	flagged.shutdown()
	plain.shutdown()


## Race.record on a full buffer: the first call asks, the next shifts the
## buffer back by 30 seconds and moves the frame count with it.
func _check_record_shift() -> void:
	var race := _default_race()
	if race == null:
		_expect(false, "record shift: no DEFAULT.TRK in STUNTS_DIR")
		return
	var shift := race.state.fps * 30
	race.rpl.resize(ReplayFile.BUFFER_SIZE)
	race.rpl[shift] = 7
	race.rewind_copies = RewindCopies.new()
	var copied := ReplayFile.BUFFER_SIZE - race.state.fps
	race.state.game_frame = copied
	race.rewind_copies.before_tick(race)
	race.state.game_frame = ReplayFile.BUFFER_SIZE
	var asked := race.record(1)
	var shifted := race.record(2)
	var got := [asked, shifted, race.rpl.size(), race.rpl[0], race.rpl[race.rpl.size() - 1], race.state.elapsed_time1, race.state.game_frame]
	_expect(got == [1, 0, ReplayFile.BUFFER_SIZE - shift + 1, 7, 2, shift, ReplayFile.BUFFER_SIZE - shift], "record shift: %s" % [got])
	race.rewind_copies.begin_rewind()
	var found := race.rewind_copies.restore(race, copied - shift)
	_expect(found and race.state.game_frame == copied - shift, "record shift: a rewind copy moves back to tick %d" % race.state.game_frame)


## Music held by set_paused stays held when the music comes on, and is freed
## with its owner. Game is outside the tree here, so nothing may play.
func _check_music(info: PluginInfo) -> void:
	await _host.switch(info, true)
	_game.settings.set_music(0)
	var tone := AudioStreamWAV.new()
	var silence := PackedByteArray()
	silence.resize(800)
	tone.data = silence
	var player := _game.sounds.play_music(tone, 0.0, Callable(), info.id)
	_game.sounds.set_paused(player, true)
	_game.settings.set_music(1)
	_game.sounds.set_music(1)
	var waits := player != null and not player.playing
	await _off(info)
	var gone := not is_instance_valid(player) or player.is_queued_for_deletion()
	_expect(waits and gone, "play_music: held after the music comes on %s, gone with its owner %s" % [waits, gone])


## Outside a race a plugin's light colour waits and the default shows; the
## colour goes with its owner, and quitting shows the default. Device 5 is fake.
func _check_lights(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var pads := Controllers.new(_game, _game.input, _game.settings)
	pads._devices[5] = {}
	pads.set_light(5, Color.MAGENTA, info.id)
	pads._update_lights()
	var waits: bool = pads._lights[5] == pads.default_light(5) and pads._light_overrides.has(5)
	await _off(info)
	pads.remove_owner(info.id)
	var gone := not pads._light_overrides.has(5)
	pads._lights[5] = Color.MAGENTA
	pads.quit()
	var reset: bool = pads._lights[5] == pads.default_light(5)
	_expect(waits and gone and reset, "lights: default outside a race %s, gone with its owner %s, default on quit %s" % [waits, gone, reset])


## A plugin's rumble switch beats Rumble for its controller alone and goes
## with its owner. Device 5 is fake.
func _check_rumble_switch(info: PluginInfo) -> void:
	await _host.switch(info, true)
	var pads := Controllers.new(_game, _game.input, _game.settings)
	pads._devices[5] = {}
	pads._devices[6] = {}
	pads.rumble_on = true
	pads.set_device_rumble(5, false, info.id)
	var got := [pads.rumble_on_for(5), pads.rumble_on_for(6)]
	pads.rumble_on = false
	got.append(pads.rumble_on_for(5))
	pads.set_device_rumble(5, true, info.id)
	got.append(pads.rumble_on_for(5))
	got.append(pads.rumble_on_for(6))
	await _off(info)
	pads.remove_owner(info.id)
	got.append(pads.rumble_on_for(5))
	pads._devices.clear()
	pads.quit()
	_expect(got == [false, true, false, true, false, false], "rumble switch: %s" % [got])


## views' track decals on DEFAULT.TRK's drawings: added, refused, shown,
## taken out, and gone at switch-off.
func _check_decals(info: PluginInfo, other_info: PluginInfo) -> void:
	await _host.switch(info, true)
	await _host.switch(other_info, true)
	var views := info.plugin.views
	var other := other_info.plugin.views
	var dir := OS.get_environment("STUNTS_DIR")
	var parent := Node3D.new()
	var scenery := TrackScenery.new(parent)
	var data := StuntsData.load_dir(dir)
	var meshes := TrackMesh.new(data)
	scenery.setup(Track.load_file(dir.path_join("DEFAULT.TRK")), meshes)
	scenery.build()
	var highway_start := scenery.placed.size()
	scenery._add_object(["gwro", 0, 0, -1, 0], 0, 0, 0.0)
	var drawings := []
	var face := Vector2i(-1, -1)
	for drawing: Dictionary in scenery.drawings():
		drawing["shape"] = data.shapes.get(drawing["shape_name"])
		drawings.append(drawing)
		for prim in (drawing["shape"] as StuntsShape).prims.size() if face.x < 0 and not drawing["animated"] else 0:
			if face.x < 0 and meshes.draws_face(drawing["shape_name"], drawing["paint"], prim):
				face = Vector2i(drawings.size() - 1, prim)
	var holder := Control.new()
	var root := FrameRoot.new(holder)
	root.decals = scenery.decals
	parent.add_child(root)
	var frame := {"root": root, "track_drawings": drawings}
	var corners := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.BACK])
	var on_drawing: Dictionary = drawings[face.x]
	var shape: StuntsShape = on_drawing["shape"]
	var face_corners := PackedVector3Array()
	for i: int in shape.prims[face.y].indices:
		face_corners.append(on_drawing["transform"] * (Vector3(shape.verts[i].x, shape.verts[i].y, -shape.verts[i].z) * ShapeMesh.SCALE))
	var on_face := {"drawing": face.x, "face": face.y, "polygon": face_corners, "colour": Color.BLACK}
	var on_ground := {"drawing": TrackDecals.GROUND, "polygon": corners, "colour": Color.BLACK}
	_warnings.take()
	var got := [views.add_track_decals(frame, "api_test.d", [on_face, on_ground]), scenery.decals.has("api_test.d"),
		views.set_track_decals_shown(frame, "api_test.d", false), views.remove_track_decals(frame, "api_test.d"),
		scenery.decals.has("api_test.d"), views.add_track_decals(frame, "api_test.d", [on_face])]
	_expect(got == [true, true, true, true, false, true] and _warnings.take().is_empty(),
		"track decals added, hidden and taken out %s" % [got])
	var plain: MeshInstance3D = scenery.decals._sets["api_test.d"]["nodes"][0]
	var surfaced := func() -> bool: return (plain.material_override as ShaderMaterial).shader.code.contains("= surface_shade(")
	got = [surfaced.call()]
	scenery.decals.set_shading({}, {"code": "vec3 surface_shade(vec3 c, int m, int p, vec3 w, vec3 f, vec3 e) { return c; }"}, 0)
	got.append(surfaced.call())
	scenery.decals.set_shading({}, {}, 0)
	got.append(surfaced.call())
	_expect(got == [false, true, false], "track decals take the track surface and let go %s" % [got])
	var stage_calls := func() -> Array:
		return [plain.material_override, scenery.decals.ground_material].map(func(material: ShaderMaterial) -> String:
			var code := material.shader.code
			return code.get_slice("= stage_shade(", 1).get_slice(";", 0) if code.contains("= stage_shade(") else "")
	var face_call := "ALBEDO, shade_world, facing"
	var ground_call := "colour, world, facing"
	var ground_number := ", %d, eye)" % MaterialColors.GROUND
	var stage_code := "vec3 stage_shade(vec3 c, vec3 w, vec3 f%s) { return c; }\nvec3 stage_depth(vec3 w) { return w; }"
	var plain_code := stage_code % ""
	for case: Array in [
			[{}, ["", ""]],
			[{"code": plain_code}, [face_call + ")", ""]],
			[{"code": plain_code, "ground": true}, [face_call + ")", ground_call + ")"]],
			[{"code": stage_code % ", int m, vec3 e", "ground": true, "material": true}, [face_call + ", shade_material, shade_eye)", ground_call + ground_number]],
			[{}, ["", ""]]]:
		scenery.decals.set_shading(case[0], {}, 0)
		got = stage_calls.call()
		_expect(got == case[1], "track decals take the shading stage %s: %s" % [case[0], got])
	got = ["road", "goup", "cfen", "sigl"].map(TrackMesh.part_of)
	_expect(got == [TrackMesh.Part.ELEMENT, TrackMesh.Part.TERRAIN, TrackMesh.Part.FENCE, TrackMesh.Part.SIGN],
		"each shape's part of the track %s" % [got])
	_expect(TrackMesh.Part.size() * TrackMesh.PART_UNIT <= TrackMesh.DRAWING_UNIT, "every track part fits below a decal's drawing")
	var off_face := on_face.duplicate()
	off_face["face"] = 9999
	var no_drawing := on_face.duplicate()
	no_drawing["drawing"] = drawings.size()
	var two_corners := on_face.duplicate()
	two_corners["polygon"] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT])
	var stray := Node3D.new()
	got = [views.add_track_decals({"root": stray}, "api_test.e", [on_face]),
		views.add_track_decals(frame, "", [on_face]), other.add_track_decals(frame, "api_test.d", [on_face]),
		views.add_track_decals(frame, "api_test.e", [off_face]), views.add_track_decals(frame, "api_test.e", [no_drawing]),
		views.add_track_decals(frame, "api_test.e", [two_corners]), views.add_track_decals(frame, "api_test.e", [5]),
		other.remove_track_decals(frame, "api_test.d"), other.set_track_decals_shown(frame, "api_test.d", true),
		scenery.decals.has("api_test.e")]
	_expect(got.all(func(g: bool) -> bool: return not g) and _warnings.take().size() == got.size() - 1,
		"track decal refusals %s" % [got])
	var still := []
	var changing := []
	for prim in (drawings[highway_start]["shape"] as StuntsShape).prims.size():
		if meshes.draws_face("gwro", 0, prim):
			var alike := meshes.draws_face_alike("gwro", TrackScenery.ANIMATED_PAINT, prim)
			(still if alike else changing).append({"drawing": highway_start, "face": prim, "polygon": corners, "colour": Color.BLACK})
	got = [still.is_empty(), changing.is_empty(), views.add_track_decals(frame, "api_test.g", still),
		views.add_track_decals(frame, "api_test.h", changing)]
	_expect(got == [false, false, true, false] and _warnings.take().size() == 1,
		"an animated drawing takes track decals on its still faces only %s" % [got])
	await _off(info)
	_warnings.take()
	got = [scenery.decals.has("api_test.d"), views.add_track_decals(frame, "api_test.f", [on_face])]
	_expect(got == [false, false] and _warnings.take().size() == 1, "switch-off removes track decals %s" % [got])
	await _host.switch(other_info, false)
	stray.free()
	holder.free()
	parent.free()


## TrackMap.path and CarSim.path_piece, next_path_piece on DEFAULT.TRK: the
## path is read-only and consistent, and the queries change nothing.
func _check_path() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	if pre == null or track == null:
		_expect(false, "path: no GAME.PRE or DEFAULT.TRK in STUNTS_DIR")
		return
	var ends := []
	var guided := []
	var start := Vector3.ZERO
	var heading := 0.0
	for query in [false, true]:
		var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		map.vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
		var count := map.vm.get_var("track_pieces_counter")
		_expect(count > 0 and map.path.size() == count and map.path.is_read_only(), "path: %d pieces for %d" % [map.path.size(), count])
		var bad := 0
		for r in Track.SIZE:
			for c in Track.SIZE:
				var item := map.item_at(c, r)
				if TrackMap.START_ELEMENTS.has(item):
					start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
					heading = int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0
		for e in map.path:
			var ok: bool = e.tiles.has_point(Vector2i(e.col, e.row)) and map.item_at(e.col, e.row) != 0 and e.is_read_only()
			for link in [e.next, e.fork]:
				ok = ok and link >= -1 and link < count
			bad += 0 if ok else 1
		_expect(bad == 0, "path: %d entries with a bad tile or link" % bad)
		var race := Race.new(map, CarData.load_car(dir, "COUN"))
		race.place(start, heading)
		var car := race.player
		var mismatch := 0
		for t in 120:
			race.step(CarSim.INPUT_ACCELERATE)
			if not query:
				guided.append(_guide_fields(car.guide))
			if query:
				var now := car.guide.piece_now
				var want: int = map.path[now].next
				var same: bool = car.path_piece() == now and car.next_path_piece() == maxi(want, 0)
				same = same and car.arrow() == car.guide.state45d and car.going_back() == (car.guide.state45b == 2)
				mismatch += 0 if same else 1
		_expect(mismatch == 0, "path: %d ticks where the queries differ from the guide" % mismatch)
		ends.append([car.position, car.heading_units])
	_expect(ends[0] == ends[1], "path: the queries changed the race: %s" % [ends])
	_check_own_tile(track, pre, start, heading, guided)


## A guide that keeps its own tile words (every two-player race) follows the
## path as the one that shares the VM's: same fields on each of the same ticks.
func _check_own_tile(track: Track, pre: ResFile, start: Vector3, heading: float, shared: Array) -> void:
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	map.vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
	var race := Race.new(map, CarData.load_car(OS.get_environment("STUNTS_DIR"), "COUN"))
	var guide := race.player.guide
	guide.own_tile = true
	race.place(start, heading)
	var differ := 0
	for t in shared.size():
		race.step(CarSim.INPUT_ACCELERATE)
		differ += 0 if _guide_fields(guide) == shared[t] else 1
	_expect(differ == 0, "own tile: %d of %d ticks differ from the shared VM words" % [differ, shared.size()])
	var at := guide.place()
	var moved := 0
	while guide.tile == at["tile"] and moved < 600:
		race.step(CarSim.INPUT_ACCELERATE)
		moved += 1
	_expect(guide.tile != at["tile"], "own tile: the car left the tile within %d ticks" % moved)
	var later := guide.tile.duplicate()
	var vm_words := guide._words()
	guide.back_to(at, false)
	_expect(guide.tile == at["tile"] and guide._words() == vm_words, "own tile: respawn point puts back the guide's tile, not the VM's")
	_expect(later != guide.tile, "own tile: the put-back tile differs from the later one")


func _guide_fields(g: TrackGuide) -> Array:
	return [g.piece_now, g.piece_prev, g.state45b, g.state45c, g.state45d, g.path_index, g.point, g.point_step, g.crossings, g.penalty, g.show_penalty]


## Race.respawn on DEFAULT.TRK: a crashed car that waits keeps the race on
## past 4 seconds, then drives on from a respawn point it gave earlier.
func _check_respawn() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	if pre == null or track == null:
		_expect(false, "respawn: no GAME.PRE or DEFAULT.TRK in STUNTS_DIR")
		return
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	map.vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
	var start := Vector3.ZERO
	var heading := 0.0
	for r in Track.SIZE:
		for c in Track.SIZE:
			var item := map.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(item):
				start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
				heading = int(TrackMap.START_ELEMENTS[item]) * TAU / 1024.0
	var race := Race.new(map, CarData.load_car(dir, "COUN"))
	race.place(start, heading)
	var car := race.player
	car.respawns = true
	for t in 60:
		race.step(CarSim.INPUT_ACCELERATE)
	var point := car.respawn_point()
	for t in 60:
		race.step(CarSim.INPUT_ACCELERATE)
	var piece := car.guide.piece_now
	car.crash(1)
	for t in 5 * race.state.fps:
		race.step(0)
	var waited := [Race.waits_respawn(car), race.state.race_over]
	var done := race.respawn(car, point)
	var at: Vector3 = point["position"]
	var back := [car.crash_state, race.state.end_kind, car.heading_units == point["heading"],
		car.guide.piece_now == point["path"]["piece"], absf(car.position.x - at.x) + absf(car.position.z - at.z) < 1.0]
	for t in 40:
		race.step(CarSim.INPUT_ACCELERATE)
	var got := [piece > 0, waited, done, back, car.crash_state, car.speed > 0]
	_expect(got == [true, [true, false], true, [0, 0, true, true, true], 0, true], "respawn: %s" % [got])


## The pad name lists agree, plugin bits are reused, and modified keys keep the
## original's codes.
func _check_input_tables() -> void:
	_expect(InputRouter.PAD_BUTTONS == Controllers.PAD.keys(), "input: PAD_BUTTONS are PAD's keys, in order")
	var names: Array = Controllers.BUTTONS.keys()
	for axis: String in ["leftx", "lefty", "rightx", "righty"]:
		names.append_array([axis + "-", axis + "+"])
	names.append_array(["lefttrigger", "righttrigger"])
	_expect(Controllers.BINDING_NAMES == names, "input: BINDING_NAMES are the buttons, signed axes and triggers")
	var router := InputRouter.new(_game.settings)
	var added := router.add_tick_value("t.a", 3) and router.add_tick_value("t.b", 2)
	var b_slot := router.plugin_actions.find("t.b#0")
	router.remove_tick_value("t.a")
	added = router.add_tick_value("t.c", 3) and added
	var bits := 0
	for i in 3:
		if (5 >> i) & 1 != 0:
			bits |= 1 << router.plugin_actions.find("t.c#%d" % i)
	_expect(added and router.tick_value("t.c", 3, bits) == 5 and router.tick_value("t.b", 2, bits) == 0
		and router.plugin_actions.find("t.b#0") == b_slot and router.plugin_actions.find("t.c#0") < b_slot,
		"input: a removed tick value's bits are reused and each value reads back")
	var first := router.plugin_actions.find("t.c#0")
	var read_before := router.tick_value("t.c", 3, bits)
	router.remove_tick_value("t.c")
	router.add_tick_value("t.d", 1)
	router.add_tick_value("t.c", 3)
	var moved := 0
	for i in 3:
		if (6 >> i) & 1 != 0:
			moved |= 1 << router.plugin_actions.find("t.c#%d" % i)
	_expect(read_before == 5 and router.plugin_actions.find("t.c#0") != first and router.tick_value("t.c", 3, moved) == 6,
		"input: a tick value read after its bits move uses the new bits")
	_expect(PluginInfo._whole("1000000000000000", -1) == 1000000000000000 and PluginInfo._whole("-1000000000000000", 7) == -1000000000000000
		and PluginInfo._whole("12345678901234567", 7) == 7, "plugin.cfg: a quoted whole number may have 16 digits")
	var keys := {}
	for key: Array in [[KEY_ESCAPE, 0, 0], [KEY_C, 0x63, 0], [KEY_C, 0x43, KEY_MASK_SHIFT], [KEY_C, 0x03, KEY_MASK_CTRL]]:
		var event := InputEventKey.new()
		event.pressed = true
		event.keycode = key[0]
		event.unicode = key[1]
		event.shift_pressed = key[2] == KEY_MASK_SHIFT
		event.ctrl_pressed = key[2] == KEY_MASK_CTRL
		keys[key] = router.key_action(event)
	var got := keys.values()
	_expect(got == ["race_escape", "camera_cycle", "camera_cycle", ""], "input: Esc, c and Shift+C act, Ctrl+C does not: %s" % [got])
	router.free()


## The results screen's outcome and lines, which split screen's panel reuses.
func _check_evaluation_lines() -> void:
	var t := func(id: String) -> String: return id + "|"
	var outcomes := [EvalScreen.outcome_of(0, 0), EvalScreen.outcome_of(5, 0), EvalScreen.outcome_of(0, 5),
		EvalScreen.outcome_of(5, 3), EvalScreen.outcome_of(5, 5), EvalScreen.outcome_of(5, 9)]
	_expect(outcomes == [2, 0, 1, 1, 0, 0], "evaluation: outcomes %s" % [outcomes])
	var times := EvalScreen.time_texts(t, 20, 1250, 100, "+") + EvalScreen.time_texts(t, 20, 0, 0)
	_expect(times == ["elt| 0:57.50+", "ppt| 0:05.00", "elt|dnf|"], "evaluation: times %s" % [times])
	var stats := {"trav_dist": 100 * 2560, "impact_speed": 0x1500, "top_speed": 0x4000, "jump_count": 3}
	var lines := EvalScreen.stat_texts(t, 100, stats) + EvalScreen.stat_texts(t, 0, {})
	_expect(lines == ["avs| 10mph|", "imp| 21mph|", "top| 64mph|", "jum|  3", "avs|  0mph|", "top|  0mph|"],
		"evaluation: statistics %s" % [lines])


## Controllers.seat_devices follows the routing of race_accelerate.
func _check_seat_devices() -> void:
	var router := InputRouter.new()
	router.route_source("joy6", {"race_accelerate": "other"})
	var pads := Controllers.new(_game, router, _game.settings)
	for id in [5, 6]:
		pads._devices[id] = {}
	var seats: Array = [pads.seat_devices(0), pads.seat_devices(1)]
	_expect(seats == [[5], [6]], "seat devices: [seat 0, seat 1] %s" % [seats])
	router.free()


## A picture's frame without a race to read, for the offset hook's argument.
class StillViews:
	extends PluginViews

	func frame(_keep := true) -> Dictionary:
		return {"time": 1.0}


## The camera_offset filter turns and widens the placed camera; with it gone the
## original's view comes back.
func _check_camera_offset() -> void:
	var view := TrackView.new()
	view.race = _default_race()
	view.views = _game.views
	view.plugins = _host
	view.plugin_views = StillViews.new(view, _host, _game.views)
	view.camera = Camera3D.new()
	root.add_child(view.camera)
	var cam := view.drive_camera
	cam.apply_view()
	cam._placed = true
	var shake := func(offset: Dictionary, _seat: int, _frame: Dictionary) -> Dictionary:
		var out := offset.duplicate()
		out["turn"] = Vector3(0.1, 0.0, 0.0)
		out["widen"] = 1.2
		return out
	_host.add_hook("camera_offset", shake, 0, "test")
	cam.apply_offset()
	var turned := is_equal_approx(view.camera.global_transform.basis.get_euler().x, 0.1)
	var widened := is_equal_approx(view.camera.fov, ShapeMesh.CAMERA_FOV * 1.2)
	_host.remove_hook("camera_offset", shake)
	cam.apply_offset()
	var back := is_equal_approx(view.camera.fov, ShapeMesh.CAMERA_FOV)
	_expect(turned and widened and back, "camera offset: [turned, widened, back] %s" % [[turned, widened, back]])
	view.camera.free()
	view.free()


## A camera_offset filter returning NaN or infinite turn and widen leaves the
## camera's transform, field of view and frustum finite, in both projections.
func _check_camera_offset_hostile() -> void:
	var view := TrackView.new()
	view.race = _default_race()
	view.views = _game.views
	view.plugins = _host
	view.plugin_views = StillViews.new(view, _host, _game.views)
	view.camera = Camera3D.new()
	root.add_child(view.camera)
	var cam := view.drive_camera
	var bad := [
		[Vector3(NAN, 0.0, 0.0), INF],
		[Vector3(INF, NAN, 0.0), NAN],
		[Vector3(0.0, 0.0, 0.1), 1.0e30],
		[Vector3.ZERO, 1.0e-30],
	]
	var finite := true
	for frustum in [false, true]:
		view.race.state.replaying = frustum
		view.replay_stopped = frustum
		cam._widen = DriveCamera.MIN_WIDEN
		cam.apply_view()
		var floor_size := view.camera.size
		var floor_fov := view.camera.fov
		for pair in bad:
			cam._widen = 1.0
			cam.apply_view()
			view.camera.global_transform = Transform3D()
			cam._placed = true
			var hostile := func(offset: Dictionary, _seat: int, _frame: Dictionary) -> Dictionary:
				var out := offset.duplicate()
				out["turn"] = pair[0]
				out["widen"] = pair[1]
				return out
			_host.add_hook("camera_offset", hostile, 0, "test")
			cam.apply_offset()
			_host.remove_hook("camera_offset", hostile)
			var camera := view.camera
			var t := camera.global_transform
			var ok := t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()
			ok = ok and not is_zero_approx(t.basis.determinant())  # NaN turns leave a zero basis
			if frustum:
				ok = ok and is_finite(camera.size) and camera.frustum_offset.is_finite() and camera.size < 1.0e6
				ok = ok and camera.size >= floor_size
			else:
				ok = ok and is_finite(camera.fov) and camera.fov <= DriveCamera.MAX_FOV
				ok = ok and camera.fov >= floor_fov
			finite = finite and ok
	_expect(finite, "camera offset hostile: transform, fov and frustum finite")
	view.camera.free()
	view.free()


class SubDashboard:
	extends Dashboard


## set_dashboard_base: one owner, its subclass made, gone with its owner.
func _check_dashboard_base() -> void:
	var views := ViewRegistry.new()
	var make := func() -> Dashboard: return SubDashboard.new()
	var first := views.set_dashboard_base(make, "a")
	var second := views.set_dashboard_base(make, "b")
	var made := views._blank_dashboard()
	views.remove_owner("a")
	var gone := views._blank_dashboard() == null
	_expect(first and not second and made is SubDashboard and gone, "dashboard base: [first, second, made, gone] %s" % [[first, second, made, gone]])
