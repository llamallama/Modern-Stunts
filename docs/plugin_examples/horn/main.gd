extends StuntsPlugin
## An example of the input layer: a plugin action, "horn.honk", on H by default (remappable: the
## Options menu's Controls pages list it under Plugins' actions, its keys are kept in
## settings.cfg [input]). No flags or env vars.
##   _plugin_loaded       adds the action (game.input.add_action), before the menus and any race
##   _action_pressed      each press of any action (the core's or a plugin's), once a frame: a honk
##                        is logged and the controller rumbles (the game controllers'
##                        "controller.rumble" service, none in a scripted launch)
##   _race_input          the race's input byte for each tick, FILTER: returned as it is (a plugin
##                        that changes it changes the race and counts as a sim plugin); here it counts
##                        the ticks the horn was held at (game.input.tick_plugin_bits, the bit of
##                        game.input.plugin_bit), as a recording beside the .RPL could keep them
##   _race_end            says how many ticks honked

var _bit := -1
var _ticks := 0


func _plugin_loaded() -> void:
	if not game.input.add_action("horn.honk", {"label": "Horn", "keys": ["H"]}):
		fail("the action horn.honk is taken")
		return
	_bit = game.input.plugin_bit("horn.honk")


func _action_pressed(action: String) -> void:
	if action != "horn.honk":
		return
	log_info("HONK!")
	var rumble: Variant = service("controller.rumble")
	if rumble != null:
		rumble.rumble(0.8, 0.2, 0.15)


func _race_input(input: int, _tick: int) -> int:
	if _bit >= 0 and game.input.tick_plugin_bits & (1 << _bit):
		_ticks += 1
	return input


func _race_start(_race: Dictionary) -> void:
	_ticks = 0


func _race_end(_race: Dictionary) -> void:
	log_info("honked for %d ticks" % _ticks)
