class_name HiddenPointer
extends Node
## Hides the system's mouse pointer over the game's picture: the menus draw
## their own, and a race shows none. MOUSE_MODE_HIDDEN does that by itself,
## except on macOS, where it hides the pointer on the whole screen. There the
## mode changes as the pointer enters and leaves the picture.

var _hides_everywhere := OS.get_name() == "macOS"


func _ready() -> void:
	var window := get_window()
	var picture := Rect2i(window.position, window.size)
	_hide(not _hides_everywhere or picture.has_point(DisplayServer.mouse_get_position()))


func _notification(what: int) -> void:
	if not _hides_everywhere:
		return
	if what == NOTIFICATION_WM_MOUSE_ENTER:
		_hide(true)
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		_hide(false)


func _hide(hidden: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if hidden else Input.MOUSE_MODE_VISIBLE
