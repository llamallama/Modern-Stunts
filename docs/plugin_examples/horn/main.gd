extends StuntsPlugin
## Example of the input layer: a remappable plugin action, "horn.honk" (H), its
## presses, and the ticks it was held, as recorded beside the .RPL.

var _bit := -1
var _ticks := 0


## Before the menus and any race, so the Controls pages list the action.
func _plugin_loaded() -> void:
	if not game.input.add_action("horn.honk", {"label": "Horn", "keys": ["H"]}):
		fail("the action horn.honk is taken")
		return
	_bit = game.input.plugin_bit("horn.honk")


## Each press of any action, once a frame; rumble is the controllers' service.
func _action_pressed(action: String) -> void:
	if action != "horn.honk":
		return
	log_info("HONK!")
	var rumble: Variant = service("controller.rumble")
	if rumble != null:
		rumble.rumble(0.8, 0.2, 0.15)


## FILTER on each tick's input byte: returned unchanged, since changing it would
## make this a sim plugin.
func _race_input(input: int, _tick: int) -> int:
	if _bit >= 0 and game.input.tick_plugin_bits & (1 << _bit):
		_ticks += 1
	return input


func _race_start(_race: Dictionary) -> void:
	_ticks = 0


func _race_end(_race: Dictionary) -> void:
	log_info("honked for %d ticks" % _ticks)
