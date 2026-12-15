class_name HiddenPointer
extends Node
## Hides the system's mouse pointer over the game's picture: the menus draw
## their own, and a race shows none. Outside it the pointer shows, because
## MOUSE_MODE_HIDDEN on macOS hides it over the title bar and desktop as well.


func _ready() -> void:
	var window := get_window()
	var picture := Rect2i(window.position, window.size)
	_hide(picture.has_point(DisplayServer.mouse_get_position()))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_ENTER:
		_hide(true)
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		_hide(false)


func _hide(hidden: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if hidden else Input.MOUSE_MODE_VISIBLE
