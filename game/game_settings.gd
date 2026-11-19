class_name GameSettings
extends RefCounted
## What the game keeps from one launch to the next (not in the original, which keeps nothing):
## user://settings.cfg, a ConfigFile, read at launch (Game) and written whenever one changes.
##   [sound]   music, effects (1 on, 0 off: audioflag2 and audioflag6), card ("ad" AdLib, "mt" MT-32
##             or a plugin's, SoundRegistry)
##   [window]  mode ("maximized", the default, "windowed" with size, or "fullscreen"), size (Vector2i)
##   [input]   <action> = the keys bound to it (InputRouter.bindings' names); an action not listed
##             has its default keys
##   [plugins] <plugin id> = true or false (a plugin found and not listed is on)
##   [plugin.<plugin id>] that plugin's own options (StuntsPlugin.get_option / set_option)
## For one launch --sound=ad|mt overrides the card and --window=WxH (debug) the window; neither is
## saved. A missing file gives the defaults (vanilla: music and effects on, the AdLib, the window
## maximized, every plugin found on). A file that cannot be read is never written over: it is renamed
## to settings.cfg.bad (.bad.1, .bad.2 ... when that is taken) and the defaults start a new one; when
## it cannot be renamed nothing is saved this launch. `path` "" keeps the settings in memory only
## (Game: scripted and headless launches without --settings=PATH).

const PATH := "user://settings.cfg"
const CARDS := ["ad", "mt"]
const WINDOW_MODES := ["maximized", "windowed", "fullscreen"]

var path := PATH
var _cfg := ConfigFile.new()
## Nothing is written this launch (the file there could not be read nor moved aside).
var _no_save := false


func load_file() -> void:
	if path.is_empty():
		return
	var err := _cfg.load(path)
	if err == OK or err == ERR_FILE_NOT_FOUND:
		return
	_cfg = ConfigFile.new()
	var aside := path + ".bad"
	var n := 0
	while FileAccess.file_exists(aside):
		n += 1
		aside = "%s.bad.%d" % [path, n]
	var moved := DirAccess.rename_absolute(path, aside)
	if moved == OK:
		push_warning("%s could not be read (error %d): kept as %s; the default settings." % [path, err, aside])
	else:
		_no_save = true
		push_warning("%s could not be read (error %d) nor renamed (error %d): the default settings, not saved." % [path, err, moved])


func save() -> void:
	if path.is_empty() or _no_save:
		return
	var err := _cfg.save(path)
	if err != OK:
		push_warning("%s could not be written (error %d)." % [path, err])


func music() -> int:
	return _switch(_cfg.get_value("sound", "music", 1))


func set_music(on: int) -> void:
	_put("sound", "music", 1 if on != 0 else 0)


func effects() -> int:
	return _switch(_cfg.get_value("sound", "effects", 1))


func set_effects(on: int) -> void:
	_put("sound", "effects", 1 if on != 0 else 0)


## The sound card's two letters, as --sound takes them.
func sound_card() -> String:
	var card := str(_cfg.get_value("sound", "card", "ad")).to_lower()
	return card if card in CARDS else "ad"


## The sound card kept, as it is (a plugin's id keeps its case; SoundRegistry), which sound_card()
## reads as "ad" when it is not the game's own.
func sound_backend() -> String:
	return str(_cfg.get_value("sound", "card", "ad"))


func set_sound_card(card: String) -> void:
	_put("sound", "card", card)


func window_mode() -> String:
	var mode := str(_cfg.get_value("window", "mode", "maximized")).to_lower()
	return mode if mode in WINDOW_MODES else "maximized"


## The windowed size; (0, 0) when none was kept.
func window_size() -> Vector2i:
	var size: Variant = _cfg.get_value("window", "size", Vector2i.ZERO)
	return size if size is Vector2i else Vector2i.ZERO


## The window as it is kept: `mode` and, windowed, its `size`.
func set_window(mode: String, size: Vector2i) -> void:
	if window_mode() == mode and (mode != "windowed" or window_size() == size):
		return
	_cfg.set_value("window", "mode", mode)
	if mode == "windowed":
		_cfg.set_value("window", "size", size)
	save()


## The keys saved for InputRouter action `action` (a PackedStringArray), null when it has its defaults.
func input_bindings(action: String) -> Variant:
	return _cfg.get_value("input", action) if _cfg.has_section_key("input", action) else null


## The keys of `action` saved; null forgets them (the defaults again).
func set_input_bindings(action: String, keys: Variant) -> void:
	if keys == null:
		if _cfg.has_section_key("input", action):
			_cfg.erase_section_key("input", action)
			save()
		return
	_put("input", action, PackedStringArray(keys))


## Plugin `id` is on: as switched on the Plugins page, else `default` (its manifest's default_on).
func plugin_enabled(id: String, default := true) -> bool:
	var on: Variant = _cfg.get_value("plugins", id, default)
	return on if on is bool else default


## Plugin `id` was switched on or off on the Plugins page (settings.cfg has its switch).
func has_plugin_switch(id: String) -> bool:
	return _cfg.has_section_key("plugins", id)


## settings.cfg has `key` in `section`.
func has_value(section: String, key: String) -> bool:
	return _cfg.has_section_key(section, key)


## The game controllers' setting `key` ([controllers]: bindings, rumble; Controllers).
func controller_value(key: String, default: Variant = null) -> Variant:
	return _cfg.get_value("controllers", key, default)


func set_controller_value(key: String, value: Variant) -> void:
	_put("controllers", key, value)


func set_plugin_enabled(id: String, on: bool) -> void:
	_put("plugins", id, on)


## An Array or Dictionary comes back as a deep copy, and set_plugin_option keeps one: the settings
## never share one with a plugin, so a change made in place is saved when it is set again.
func plugin_option(id: String, key: String, default: Variant = null) -> Variant:
	return _own(_cfg.get_value("plugin." + id, key, default))


func set_plugin_option(id: String, key: String, value: Variant) -> void:
	_put("plugin." + id, key, _own(value))


static func _own(value: Variant) -> Variant:
	if value is Array or value is Dictionary:
		return value.duplicate(true)
	return value


## Entry `key` of `section` taken out of settings.cfg (saved) when it is there: one no longer read.
func forget(section: String, key: String) -> void:
	if _cfg.has_section_key(section, key):
		_cfg.erase_section_key(section, key)
		save()


func _put(section: String, key: String, value: Variant) -> void:
	if _cfg.has_section_key(section, key) and typeof(_cfg.get_value(section, key)) == typeof(value) and _cfg.get_value(section, key) == value:
		return
	_cfg.set_value(section, key, value)
	save()


## A kept switch as 1 or 0 (on when it is not a number).
static func _switch(v: Variant) -> int:
	return 0 if (v is int or v is float or v is bool) and int(v) == 0 else 1
