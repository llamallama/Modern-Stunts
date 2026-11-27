extends RefCounted
## The base of the entry object's groups: their plugin's record, the warning
## a refused call logs, and the check that a file name is a name, not a path.

static var _scheme := RegEx.create_from_string("^[A-Za-z][A-Za-z0-9+.-]*:")

var _record: PluginRecord
var _group_name: String


func _init(record: PluginRecord, group_name: String) -> void:
	_record = record
	_group_name = group_name


## Why `name` is not a file name, "" when it is one; `folder` allows "".
static func name_problem(name: String, folder := false) -> String:
	if name.is_empty():
		return "" if folder else "a file name is empty"
	if name.begins_with("/"):
		return "%s starts with a slash" % name
	if _scheme.search(name) != null:
		return "%s starts with a scheme" % name
	if name.contains("\\"):
		return "%s holds a backslash" % name
	var parts := name.split("/")
	if parts.has(".") or parts.has(".."):
		return "%s has a . or .. part" % name
	return ""


func _id() -> String:
	return _record.info.id if _record != null and _record.info != null else ""


## True, with a warning, when the plugin is switched off or failed.
func _off(call_name: String) -> bool:
	if _record != null and _record.live():
		return false
	_warn(call_name, "called after the plugin was switched off")
	return true


## Logs "[<id>] <group>.<call>: <why>" and returns false.
func _refuse(call_name: String, why: String) -> bool:
	_warn(call_name, why)
	return false


## True, with a warning, while another plugin holds the place `held`.
func _held_by_other(call_name: String, held: Dictionary, what: String) -> bool:
	if held.is_empty() or held["owner"] == _id():
		return false
	_refuse(call_name, "%s is %s's" % [what, held["owner"]])
	return true


func _warn(call_name: String, why: String) -> void:
	push_warning("%s%s.%s: %s" % [PluginHost.tag(_id()), _group_name, call_name, why])
