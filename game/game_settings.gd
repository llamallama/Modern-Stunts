class_name GameSettings
extends RefCounted
## settings.cfg, kept between launches (not in the original); its sections are
## in docs/formats.md. `path` "" keeps the settings in memory only.

const PATH := "user://settings.cfg"
const CARDS := ["ad", "mt"]
const MAX_WINDOW := 16384
const MAX_BINDINGS := 64
const WINDOW_MODES := ["maximized", "windowed", "fullscreen"]

var path := PATH
var _cfg := ConfigFile.new()
## The file could be neither read nor moved aside.
var _no_save := false


func load_file() -> void:
	if path.is_empty():
		return
	if DirAccess.dir_exists_absolute(path):
		_no_save = true
		push_warning("%s is a folder, not a settings file: the default settings, not saved." % path)
		return
	if not FileAccess.file_exists(path):
		return
	# ConfigFile.load would build Objects from the file's values
	var why: Array[String] = []
	var parsed: Variant = SettingsText.load(path, why)
	if parsed is Dictionary:
		for section: String in parsed:
			for key: String in parsed[section]:
				_cfg.set_value(section, key, parsed[section][key])
		return
	_cfg = ConfigFile.new()
	var aside := path + ".bad"
	var n := 0
	while FileAccess.file_exists(aside):
		n += 1
		aside = "%s.bad.%d" % [path, n]
	var moved := DirAccess.rename_absolute(path, aside)
	if moved == OK:
		push_warning("%s %s: kept as %s; the default settings." % [path, why[0], aside])
	else:
		_no_save = true
		push_warning("%s %s and cannot be renamed (error %d): the default settings, not saved." % [path, why[0], moved])


## Written beside it, then renamed over it: a crash mid-write keeps the old file.
func save() -> void:
	if path.is_empty() or _no_save:
		return
	var temp := path + ".tmp"
	if SafeWrite.is_link(temp):
		push_warning("%s is a symbolic link: not written." % temp)
		return
	var err := _cfg.save(temp)
	if err == OK:
		err = DirAccess.rename_absolute(temp, path)
	if err != OK:
		DirAccess.remove_absolute(temp)
		push_warning("%s could not be written (error %d)." % [path, err])


func music() -> int:
	return _switch(_cfg.get_value("sound", "music", 1))


func set_music(on: int) -> void:
	_put("sound", "music", 1 if on != 0 else 0)


func effects() -> int:
	return _switch(_cfg.get_value("sound", "effects", 1))


func set_effects(on: int) -> void:
	_put("sound", "effects", 1 if on != 0 else 0)


## "ad" or "mt", as --sound takes them; default_card() when none is kept.
func sound_card() -> String:
	var card := sound_backend().to_lower()
	return card if card in CARDS else default_card()


## As kept: a plugin's card id, which sound_card() reads as default_card().
func sound_backend() -> String:
	return str(_cfg.get_value("sound", "card", default_card()))


## The MT-32 when its ROMs are there, else the AdLib.
static func default_card() -> String:
	return "ad" if Sound.mt32_roms().is_empty() else "mt"


func set_sound_card(card: String) -> void:
	_put("sound", "card", card)


## [stunts] folder: the Stunts 1.1 folder the player picked; "" for none.
func stunts_dir() -> String:
	var dir: Variant = _cfg.get_value("stunts", "folder", "")
	return dir if dir is String else ""


func set_stunts_dir(dir: String) -> void:
	_put("stunts", "folder", dir)


## [graphics] fps_counter: 1 on, 0 off; off when missing or not a number.
func fps_counter() -> bool:
	var v: Variant = _cfg.get_value("graphics", "fps_counter", 0)
	return (v is int or v is float or v is bool) and int(v) != 0


func set_fps_counter(on: bool) -> void:
	_put("graphics", "fps_counter", 1 if on else 0)


func window_mode() -> String:
	var mode := str(_cfg.get_value("window", "mode", "maximized")).to_lower()
	return mode if mode in WINDOW_MODES else "maximized"


## (0, 0) when none was kept.
func window_size() -> Vector2i:
	var size: Variant = _cfg.get_value("window", "size", Vector2i.ZERO)
	if not size is Vector2i or size.x < 1 or size.y < 1 or size.x > MAX_WINDOW or size.y > MAX_WINDOW:
		return Vector2i.ZERO
	return size


func set_window(mode: String, size: Vector2i) -> void:
	if window_mode() == mode and (mode != "windowed" or window_size() == size):
		return
	_cfg.set_value("window", "mode", mode)
	if mode == "windowed":
		_cfg.set_value("window", "size", size)
	save()


## A PackedStringArray, null when the action has its defaults (or a value of
## another type was saved).
func input_bindings(action: String) -> Variant:
	var v: Variant = _cfg.get_value("input", action) if _cfg.has_section_key("input", action) else null
	if not (v is Array or v is PackedStringArray):
		return null
	return PackedStringArray(_strings(v))


## The String entries of `list`, up to MAX_BINDINGS.
static func _strings(list: Variant) -> Array:
	var out := []
	for k in list:
		if k is String and out.size() < MAX_BINDINGS:
			out.append(k)
	return out


## null forgets them (the defaults again).
func set_input_bindings(action: String, keys: Variant) -> void:
	if keys == null:
		if _cfg.has_section_key("input", action):
			_cfg.erase_section_key("input", action)
			save()
		return
	_put("input", action, PackedStringArray(keys))


## `default`: the manifest's default_on, for a plugin never switched.
func plugin_enabled(id: String, default := true) -> bool:
	var on: Variant = _cfg.get_value("plugins", id, default)
	return on if on is bool else default


func has_plugin_switch(id: String) -> bool:
	return _cfg.has_section_key("plugins", id)


func has_value(section: String, key: String) -> bool:
	return _cfg.has_section_key(section, key)


## [controllers]: bindings, rumble, rumble_off, lights.
func controller_value(key: String, default: Variant = null) -> Variant:
	return _cfg.get_value("controllers", key, default)


## A bool setting, `default` when another type was saved.
func controller_flag(key: String, default: bool) -> bool:
	var v: Variant = _cfg.get_value("controllers", key, default)
	return v if v is bool else default


## The saved bindings: {action: Array of Strings}, what is not that left out.
func controller_bindings() -> Dictionary:
	var out := {}
	var saved: Variant = _cfg.get_value("controllers", "bindings", {})
	if not saved is Dictionary:
		return out
	for action: Variant in saved:
		var list: Variant = saved[action]
		if not (action is String and (list is Array or list is PackedStringArray)):
			continue
		out[action] = _strings(list)
	return out


func set_controller_value(key: String, value: Variant) -> void:
	_put("controllers", key, value)


func set_plugin_enabled(id: String, on: bool) -> void:
	_put("plugins", id, on)


## The player took the warning for plugins from outside the game.
func outside_plugins_agreed() -> bool:
	var v: Variant = _cfg.get_value("warnings", "outside_plugins", false)
	return v is bool and v


func set_outside_plugins_agreed() -> void:
	_put("warnings", "outside_plugins", true)


## Arrays and Dictionaries are deep-copied both ways: a change made in place is
## saved only when set again.
func plugin_option(id: String, key: String, default: Variant = null) -> Variant:
	var section := "plugin." + id
	return _own(_cfg.get_value(section, key) if _cfg.has_section_key(section, key) else default)


func set_plugin_option(id: String, key: String, value: Variant) -> void:
	_put("plugin." + id, key, _own(value))


static func _own(value: Variant) -> Variant:
	if value is Array or value is Dictionary:
		return value.duplicate(true)
	return value


## Removes (and saves) an entry no longer read.
func forget(section: String, key: String) -> void:
	if _cfg.has_section_key(section, key):
		_cfg.erase_section_key(section, key)
		save()


func _put(section: String, key: String, value: Variant) -> void:
	if _cfg.has_section_key(section, key) and typeof(_cfg.get_value(section, key)) == typeof(value) and _cfg.get_value(section, key) == value:
		return
	_cfg.set_value(section, key, value)
	save()


## On when not a number.
static func _switch(v: Variant) -> int:
	return 0 if (v is int or v is float or v is bool) and int(v) == 0 else 1
