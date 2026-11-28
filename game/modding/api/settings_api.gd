extends "api_group.gd"
## The entry object's `settings`: the plugin's saved settings, and its options,
## which its settings screen shows; switch-off removes the options add added.

## Levels a value may nest, the outermost 1: set_setting compares with ==,
## which Godot stops at MAX_RECURSION 100 (core/typedefs.h), 2 per level.
const MAX_EQUAL_DEPTH := 51

## Kept apart from the record, which lets go of it when the plugin fails.
var _host: PluginHost


func _init(record: PluginRecord) -> void:
	super(record, "settings")
	_host = record.host


## Setting `key`, fitted to its option's spec; when unset, `default` if given,
## else the option's default.
func value(key: String, default: Variant = null) -> Variant:
	# a failed race plugin's race code reads the race's values until it ends
	var recorded := _host.race_option(_id(), key)
	if not _record.live() and not recorded.is_empty():
		return recorded[0]
	if _off("value"):
		return null
	return _host.option_value(_record.info, key, default)


## Sets and saves setting `key`; false for a value that it cannot hold.
## _setting_changed runs when the value is new.
func set_value(key: String, new_value: Variant) -> bool:
	if _off("set_value"):
		return false
	var spec := _record.info.option_spec(key)
	if not spec.is_empty() and not PluginInfo.takes_value(spec, new_value):
		return _refuse("set_value", "option %s does not take %s" % [key, str(new_value)])
	if spec.is_empty() and not _storable(new_value):
		return _refuse("set_value", "setting %s holds a bool, number, string, or an array or dictionary of those" % key)
	_host.set_setting(_id(), key, new_value)
	return true


## Adds option `key` (spec keys in plugin-cfg.md); false for an empty or taken
## key, or an invalid spec.
func add(key: String, spec: Dictionary) -> bool:
	if _off("add"):
		return false
	if not _record.info.option_spec(key).is_empty():
		return _refuse("add", "option %s is taken" % key)
	var why := _record.info.add_option(key, spec)
	if why != "":
		return _refuse("add", "option \"%s\" %s" % [key, why])
	return true


## Takes out option `key` that add added; false when add did not add it.
func remove(key: String) -> bool:
	if _off("remove"):
		return false
	var info := _record.info
	if info.option_spec(key).is_empty() or info.manifest_options.any(
			func(spec: Dictionary) -> bool: return spec["key"] == key):
		return _refuse("remove", "add did not add option %s" % key)
	info.remove_option(key)
	return true


## Option `key`'s spec; empty when it is not an option (no warning).
func spec_of(key: String) -> Dictionary:
	if _off("spec_of"):
		return {}
	return _record.info.option_spec(key).duplicate(true)


## True for what settings.cfg keeps: a bool, number or string, or an array or
## dictionary of those, nested up to MAX_EQUAL_DEPTH.
static func _storable(v: Variant, depth := 1) -> bool:
	var inner := func(e: Variant) -> bool: return _storable(e, depth + 1)
	match typeof(v):
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return true
		TYPE_ARRAY:
			return depth <= MAX_EQUAL_DEPTH and (v as Array).all(inner)
		TYPE_DICTIONARY:
			var d: Dictionary = v
			return depth <= MAX_EQUAL_DEPTH and d.keys().all(inner) and d.values().all(inner)
	return false
