class_name FrameBlinker
extends RefCounted
## mouse_timer_sprite_unk: the picked frame in colour A for the second half of
## each 60 ticks, B the first, drawn on change; one blinker per menu screen.

var time := 0
var colour := 0


func reset() -> void:
	time = 0
	colour = 0


## Returns the ticks gone by since the last call.
func frame(screen: MenuScreen, x1: int, y1: int, x2: int, y2: int) -> int:
	var delta := screen.timer_get_delta()
	time += delta
	while time > 60:
		time -= 60
	var picked := Menus.FRAME_COLOUR_A if time > 30 else Menus.FRAME_COLOUR_B
	if colour != picked:
		colour = picked
		screen.video.frame(x1, y1, x2, y2, picked)
	return delta
