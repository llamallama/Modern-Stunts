extends HeadlessTool
## What the plugin tests share: a game and host without a window, and the
## search for what a switched-off plugin left behind.

## Not searched: they name plugins by id by design, or lead back to the roots.
var _skip: Array = [GameSettings, PluginInfo, PluginHost, Game]

var _game: Game
var _host: PluginHost
var _bad := 0


## A Game that the tests can put in a race without making one.
class TestGame:
	extends Game
	var racing := false

	func in_race() -> bool:
		return racing or super()

	## A drive at tick 10 that rewind_by holds at `held`, -1 while it drives.
	var held := -1

	func rewind_by(ticks: int) -> int:
		if not racing:
			return super(ticks)
		held = clampi(10 - ticks, 0, 10)
		return held

	func drive_on() -> bool:
		if held < 0:
			return super()
		held = -1
		return true


func _make_game() -> void:
	_game = TestGame.new()
	_game.settings.path = ""
	_game.input = InputRouter.new(_game.settings)
	root.add_child(_game.input)
	_game.sounds.game = _game
	ViewRegistry.current = _game.views
	_host = PluginHost.new(_game, _game.settings)
	_game.plugins = _host
	_host.use_temp_data()
	_game.input.host = _host


func _set_racing(on: bool) -> void:
	(_game as TestGame).racing = on


func _found(id: String) -> PluginInfo:
	for info in _host.found:
		if info.id == id:
			return info
	return null


## DEFAULT.TRK's race from its start line, with computer driver 1 as the
## opponent when `opponent` (a second player's when `human_opponent`) and
## `sim_plugins` its plugins; null without the files.
func _default_race(opponent := false, sim_plugins: SimPlugins = null, human_opponent := false) -> Race:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	if pre == null or track == null:
		return null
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
	var driver: OpponentData = OpponentData.load_driver(dir, 1) if opponent else null
	var car := CarData.load_car(dir, "COUN")
	var opp_car := CarData.load_car(dir, "COUN") if opponent else null
	if _host != null:  # the plugins' car_data filter, as TrackView runs it
		car = _host.sim.filter_car(car, "COUN", "player")
		if opp_car != null:
			opp_car = _host.sim.filter_car(opp_car, "COUN", "opponent")
	var race := Race.new(map, car, driver, opp_car)
	race.human_opponent = human_opponent
	race.set_plugins(sim_plugins)
	race.place(start, heading)
	return race


## Game.data_dir comes from its screen; one with the game's palette also
## rereads its files when a switch changes the layers.
func _open_game_folder(dir: String) -> void:
	GameFiles.setup(dir)
	var pvs := ResFile.load_file(dir.path_join("SDMAIN.PVS"))
	_game._screen = MenuScreen.new()
	_game._screen.input = _game.input
	root.add_child(_game._screen)
	_game._screen.setup(dir, StuntsData.parse_palette(pvs.chunks["!pal"]))


func _close_game_folder() -> void:
	_game._screen.free()
	_game._screen = null


func _expect(ok: bool, what: String) -> void:
	print("%s %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_bad += 1


func _check_on(info: PluginInfo, when: String) -> void:
	var places := _holders(info.id, info.plugin)
	print("%s %s: in %d places" % [info.id, when, places.size()])
	# a data plugin patches files only with a game folder
	var data_only: bool = Array(info.layers).all(func(l: String) -> bool: return l == "data" or l == "sound")
	if places.is_empty() and not (data_only and GameFiles.root == ""):
		print("FAIL %s: found nowhere while on, so the search cannot see it" % info.id)
		_bad += 1


func _off(info: PluginInfo) -> void:
	var plugin := info.plugin
	await _host.switch(info, false)
	var places := _holders(info.id, plugin)
	if info in _host.loaded:
		places.append("PluginHost.loaded")
	if info.plugin != null:
		places.append("PluginInfo.plugin")
	print("%s switched off: %s" % [info.id, "clean" if places.is_empty() else "still in " + ", ".join(places)])
	if not places.is_empty():
		_bad += 1


## Where plugin `id` (or its `plugin` object) is still held.
func _holders(id: String, plugin: Object) -> PackedStringArray:
	var out := PackedStringArray()
	# GameFiles drops a plugin's files by its info, not as a registry by owner
	var roots := {"hooks": _host._hooks, "services": _host._services, "GameFiles": GameFiles}
	roots.merge(_host.owner_registries())
	var seen := {}
	for name: String in roots:
		_find(roots[name], id, plugin, name, seen, out, 0)
	return out


func _find(v: Variant, id: String, plugin: Object, path: String, seen: Dictionary, out: PackedStringArray, depth: int) -> void:
	if depth > 8 or out.size() >= 20:
		return
	match typeof(v):
		TYPE_STRING, TYPE_STRING_NAME:
			if str(v) == id:
				out.append(path)
		TYPE_CALLABLE:
			var c: Callable = v
			if c.is_valid() and c.get_object() == plugin:
				out.append(path + " (callable)")
		TYPE_ARRAY:
			var a: Array = v
			for i in a.size():
				_find(a[i], id, plugin, "%s[%d]" % [path, i], seen, out, depth + 1)
		TYPE_DICTIONARY:
			var d: Dictionary = v
			for k: Variant in d:
				_find(k, id, plugin, "%s key %s" % [path, str(k)], seen, out, depth + 1)
				_find(d[k], id, plugin, "%s[%s]" % [path, str(k)], seen, out, depth + 1)
		TYPE_OBJECT:
			var o: Object = v
			if o == null or not is_instance_valid(o):
				return
			if o == plugin:
				out.append(path + " (the plugin)")
				return
			if seen.has(o.get_instance_id()) or _skip.any(func(c: Variant) -> bool: return is_instance_of(o, c)):
				return
			seen[o.get_instance_id()] = true
			for p: Dictionary in o.get_property_list():
				if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
					_find(o.get(p["name"]), id, plugin, "%s.%s" % [path, p["name"]], seen, out, depth + 1)
