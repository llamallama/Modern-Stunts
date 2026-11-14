class_name MenuScript
extends Node
## Debug (--menu-script=FILE, with --out=DIR): plays a list of input events into the game at fixed
## frames through Godot's own input (Input.parse_input_event), so the menus read them as keys and the
## race as held keys, and saves screenshots. Run with --fixed-fps so the frames, and with them every
## timer and dissolve, are the same each run; the random numbers are seeded, so the clouds and the
## evaluation's texts are too (tools/menu_check.sh).
##
## Lines are "FRAME ACTION [ARG...]", "#" starts a comment:
##   key NAME        a key pressed and let go (Godot key names; Return for Enter, Escape, Up, Left ...)
##   down NAME / up NAME   a key held down / let go
##   type TEXT       the text typed, one character a frame from FRAME on
##   mouse X Y       the mouse moved to (X, Y) of the original's 320x200 picture
##   click [right]   the left (or right) button pressed for two frames where the mouse is
##   shot NAME       the window saved as OUT/NAME.png
##   quit            the game ends

var _events := {}  # frame -> Array of [action, args]
var _frame := 0
var _out := ""
var _screen: MenuScreen
var _mouse := Vector2.ZERO


func setup(path: String, out_dir: String, screen: MenuScreen) -> void:
	seed(1)
	_screen = screen
	_out = out_dir
	if _out != "":
		DirAccess.make_dir_recursive_absolute(_out)
	for raw in FileAccess.get_file_as_string(path).split("\n"):
		var line := raw.split("#")[0].strip_edges()
		if line == "":
			continue
		var parts := line.split(" ", false)
		var frame := int(parts[0])
		if parts[1] == "type":
			var typed := " ".join(parts.slice(2))
			for i in typed.length():
				_add(frame + i, "char", [typed[i]])
		else:
			_add(frame, parts[1], parts.slice(2))


func _add(frame: int, action: String, args: Array) -> void:
	if not _events.has(frame):
		_events[frame] = []
	_events[frame].append([action, args])


func _process(_delta: float) -> void:
	_frame += 1
	for e in _events.get(_frame, []):
		_run(e[0], e[1])


func _run(action: String, args: Array) -> void:
	match action:
		"key":
			_key(args[0], true)
			_key(args[0], false)
		"down":
			_key(args[0], true)
		"up":
			_key(args[0], false)
		"char":
			for pressed in [true, false]:
				var ev := InputEventKey.new()
				ev.unicode = args[0].unicode_at(0)
				ev.keycode = OS.find_keycode_from_string(args[0].to_upper())
				ev.pressed = pressed
				Input.parse_input_event(ev)
		"mouse":
			var p := _screen.to_screen(Vector2(float(args[0]) + 0.5, float(args[1]) + 0.5))
			var ev := InputEventMouseMotion.new()
			ev.position = p
			ev.relative = p - _mouse
			_mouse = p
			Input.parse_input_event(ev)
		"click":
			# held for two frames: input_checking reads the buttons' state once a frame
			var button := "right" if args.size() > 0 and args[0] == "right" else "left"
			_run("button", [button, "down"])
			_add(_frame + 2, "button", [button, "up"])
		"button":
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_RIGHT if args[0] == "right" else MOUSE_BUTTON_LEFT
			ev.position = _mouse
			ev.pressed = args[1] == "down"
			Input.parse_input_event(ev)
		"shot":
			if _out != "":
				get_viewport().get_texture().get_image().save_png(_out.path_join(args[0] + ".png"))
		"quit":
			get_tree().quit()
		_:
			push_error("MenuScript: unknown action " + action)


func _key(name: String, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = OS.find_keycode_from_string("Enter" if name == "Return" else name)
	if ev.keycode == KEY_NONE:
		push_error("MenuScript: no key named " + name)
	ev.physical_keycode = ev.keycode
	ev.pressed = pressed
	Input.parse_input_event(ev)
