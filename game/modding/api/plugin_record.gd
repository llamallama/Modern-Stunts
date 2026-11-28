class_name PluginRecord
extends RefCounted
## What one switched-on plugin made through its entry object, undone at
## switch-off; registries that remove by owner keep doing so themselves.

var host: PluginHost
var info: PluginInfo
var _undo: Array[Callable] = []


func _init(the_host: PluginHost, the_info: PluginInfo) -> void:
	host = the_host
	info = the_info


func live() -> bool:
	return host != null


## `undo` runs when the plugin is switched off or fails.
func add(undo: Callable) -> void:
	_undo.append(undo)


## Runs the undo callables, newest first, and lets go of the host.
func release() -> void:
	var undo := _undo
	_undo = []
	undo.reverse()
	for fn in undo:
		if fn.is_valid():
			fn.call()
	host = null
