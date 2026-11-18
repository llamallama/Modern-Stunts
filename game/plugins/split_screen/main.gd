extends StuntsPlugin
## The split screen plugin (res://plugins/split_screen/, off until switched on: plugin.cfg's default_on;
## not in the original): two players. The opponent picked in the opponent menu races in the car picked
## there, driven by a second player instead of the computer (drive_opponent: CarSim.human, player_op
## with the player's rules and penalties), and the race is drawn twice (set_split_screen: SplitView),
## the player's view first (above, or on the left), the second player's in the other half, each with
## its own camera and dashboard. The race is over once both cars have ended; the evaluation shows the
## second player's time as the opponent's (with its penalty). A race without an opponent is the
## player's alone, in the whole window. A sim plugin: its races enter no high score table, its replays
## need it (the second player's input is recorded beside the .RPL as plugin action bits).
## No flags or env vars; its options are in user://settings.cfg's [plugin.split_screen]: layout ("Above
## and below" or "Side by side"), controller (the second player's: "Second controller", "First
## controller" (the player then on the keyboard) or "None", the controllers counted in the order
## Godot numbers them) and gears (a race option: "Automatic" or "Manual", the second player's gearbox).
## Second player's keys (actions, remappable on the Controls pages): I accelerate, K brake, J left, L
## right, U shift up, O shift down (recorded: plugin action bits); P next camera, Semicolon dashboard,
## Apostrophe follow the other car (cosmetic). Their controller routes the race's and the camera's
## actions to these (InputRouter.route_source), F1-F4 to none.

## The second player's driving actions and the input byte bit each gives (CarSim's).
const DRIVE := {
	"split.p2_accelerate": {"label": "Player 2: accelerate", "keys": ["I"], "bit": CarSim.INPUT_ACCELERATE},
	"split.p2_brake": {"label": "Player 2: brake", "keys": ["K"], "bit": CarSim.INPUT_BRAKE},
	"split.p2_left": {"label": "Player 2: steer left", "keys": ["J"], "bit": CarSim.INPUT_STEER_LEFT},
	"split.p2_right": {"label": "Player 2: steer right", "keys": ["L"], "bit": CarSim.INPUT_STEER_RIGHT},
	"split.p2_shift_up": {"label": "Player 2: shift up", "keys": ["U"], "bit": 0x10},
	"split.p2_shift_down": {"label": "Player 2: shift down", "keys": ["O"], "bit": 0x20},
}
## The second view's camera actions and their DriveCamera.key codes.
const CAMERA := {
	"split.p2_camera": {"label": "Player 2: next camera", "keys": ["P"], "code": "c"},
	"split.p2_dashboard": {"label": "Player 2: dashboard", "keys": ["Semicolon"], "code": "d"},
	"split.p2_follow": {"label": "Player 2: follow the other car", "keys": ["Apostrophe"], "code": "t"},
}
## What the second player's controller gives in place of the race's and the camera's actions.
const ROUTE := {
	"race_accelerate": "split.p2_accelerate", "race_brake": "split.p2_brake", "race_left": "split.p2_left",
	"race_right": "split.p2_right", "race_shift_up": "split.p2_shift_up", "race_shift_down": "split.p2_shift_down",
	"camera_cycle": "split.p2_camera", "camera_dashboard": "split.p2_dashboard", "camera_follow": "split.p2_follow",
	"camera_1": "", "camera_2": "", "camera_3": "", "camera_4": "",
}
const LAYOUTS := {"Above and below": "rows", "Side by side": "columns"}

## The controller routed to the second player ("joy<n>", "" none).
var _routed := ""


func _plugin_loaded() -> void:
	for action: String in DRIVE:
		var spec: Dictionary = DRIVE[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"]})
	for action: String in CAMERA:
		var spec: Dictionary = CAMERA[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "cosmetic": true})
	drive_opponent(_opponent_input)
	_apply_layout()


func _plugin_unloading() -> void:
	_routed = ""  # the host takes the actions and the route away


func _option_changed(plugin_id: String, key: String, _value: Variant) -> void:
	if plugin_id == info.id and key == "layout":
		_apply_layout()


func _apply_layout() -> void:
	var keys := {}
	for action: String in CAMERA:
		keys[action] = CAMERA[action]["code"]
	set_split_screen(str(LAYOUTS.get(str(get_option("layout")), "rows")), keys)


## Each frame: the second player's controller routed to their actions (again when the controllers or
## the option change).
func _input_frame(input: InputRouter, _delta: float) -> void:
	var pads := Input.get_connected_joypads()
	pads.sort()
	var want := ""
	match str(get_option("controller")):
		"Second controller":
			if pads.size() > 1:
				want = "joy%d" % pads[1]
		"First controller":
			if pads.size() > 0:
				want = "joy%d" % pads[0]
	if want == _routed:
		return
	if _routed != "":
		input.unroute_source(_routed)
	_routed = want
	if want != "":
		input.route_source(want, ROUTE, info.id)


## The second player's gearbox (a race option), at each start of the race.
func _sim_reset(race: Race) -> void:
	if race.opponent != null and race.opponent.human:
		race.opponent.automatic = str(get_option("gears")) != "Manual"


## The second player's input byte for a tick from its recorded action bits: accelerate before brake,
## left before right, as the player's (InputRouter.race_input).
func _opponent_input(race: Race) -> int:
	var bits := race.state.plugin_bits
	var input := 0
	if _on(bits, "split.p2_accelerate"):
		input |= CarSim.INPUT_ACCELERATE
	elif _on(bits, "split.p2_brake"):
		input |= CarSim.INPUT_BRAKE
	if _on(bits, "split.p2_left"):
		input |= CarSim.INPUT_STEER_LEFT
	elif _on(bits, "split.p2_right"):
		input |= CarSim.INPUT_STEER_RIGHT
	for action in ["split.p2_shift_up", "split.p2_shift_down"]:
		if _on(bits, action):
			input |= int(DRIVE[action]["bit"])
	return input


func _on(bits: int, action: String) -> bool:
	var bit: int = game.input.plugin_bit(action) if game != null and game.input != null else -1
	return bit >= 0 and (bits >> bit) & 1 != 0
