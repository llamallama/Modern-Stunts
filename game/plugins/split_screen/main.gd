extends StuntsPlugin
## The split screen plugin (res://plugins/split_screen/, off until switched on: plugin.cfg's default_on;
## not in the original): two players. The opponent menu's Player 2, after the six drivers, races in the
## car picked for it there, driven by a second player (drive_opponent: CarSim.human, player_op with
## the player's rules and penalties; its .RPL names driver 1 in its place); a driver picked races as
## the computer; its picture there the silhouette in player2.png (from "Bearded man portrait" by
## freestocks.org, CC0 1.0: https://www.flickr.com/photos/135396164@N05/30162262342, cropped to head
## and shoulders, the wall taken away), and the race is drawn twice side by side (set_split_screen:
## SplitView; above and below would squeeze the dashboards), the player's view on the left, the second
## player's on the right, each with its own camera and dashboard. The race is over once both cars have ended; the evaluation shows the
## second player's time as the opponent's (with its penalty). A race against the computer or
## the clock is the player's alone, in the whole window. A sim plugin: its races enter no high score table, its replays
## need it (the second player's input is recorded beside the .RPL as plugin action bits).
## No flags or env vars; its options are in user://settings.cfg's [plugin.split_screen]: controller (the
## second player's: "Second controller", "First controller" (the player then on the keyboard) or
## "None", the controllers counted in the order Godot numbers them) and gears (a race option: "Automatic" or "Manual", the second player's gearbox).
## Second player's keys (actions, remappable on the Controls pages' Player 2 keys): I accelerate, K brake, J left, L
## right, U shift up, O shift down (recorded: plugin action bits); P next camera, Semicolon dashboard,
## Apostrophe follow the other car (cosmetic). Their controller buttons are their own too (the
## controller plugin's bindings of these actions, by default the same buttons as the player's), set on
## the Controls pages' Player 2 buttons (p2_bindings.gd: player 1's Race and Cameras groups standing for
## these copies, add_action's "mirrors", which the Controller buttons pages leave out): their
## controller gives only these, the player's controllers only the player's (InputRouter.route_source:
## the other player's actions and F1-F4 to none).

## The second player's driving actions and the input byte bit each gives (CarSim's).
const DRIVE := {
	"split.p2_accelerate": {"mirrors": "race_accelerate", "label": "Player 2: accelerate", "keys": ["I"], "bit": CarSim.INPUT_ACCELERATE,
		"pad": ["face_bottom", "trigger_right", "dpad_up", "left_stick_up"]},
	"split.p2_brake": {"mirrors": "race_brake", "label": "Player 2: brake", "keys": ["K"], "bit": CarSim.INPUT_BRAKE,
		"pad": ["face_left", "trigger_left", "dpad_down", "left_stick_down"]},
	"split.p2_left": {"mirrors": "race_left", "label": "Player 2: steer left", "keys": ["J"], "bit": CarSim.INPUT_STEER_LEFT,
		"pad": ["dpad_left", "left_stick_left"]},
	"split.p2_right": {"mirrors": "race_right", "label": "Player 2: steer right", "keys": ["L"], "bit": CarSim.INPUT_STEER_RIGHT,
		"pad": ["dpad_right", "left_stick_right"]},
	"split.p2_shift_up": {"mirrors": "race_shift_up", "label": "Player 2: shift up", "keys": ["U"], "bit": 0x10, "pad": ["shoulder_right"]},
	"split.p2_shift_down": {"mirrors": "race_shift_down", "label": "Player 2: shift down", "keys": ["O"], "bit": 0x20, "pad": ["shoulder_left"]},
}
## The second view's camera actions and their DriveCamera.key codes.
const CAMERA := {
	"split.p2_camera": {"mirrors": "camera_cycle", "label": "Player 2: next camera", "keys": ["P"], "code": "c", "pad": ["face_top"]},
	"split.p2_dashboard": {"mirrors": "camera_dashboard", "label": "Player 2: dashboard", "keys": ["Semicolon"], "code": "d", "pad": ["select"]},
	"split.p2_follow": {"mirrors": "camera_follow", "label": "Player 2: follow the other car", "keys": ["Apostrophe"], "code": "t", "pad": ["stick_right"]},
}
## What the second player's controller does not give besides each action a second player's copies
## ("mirrors", another plugin's too) stand for: the player's cameras that have no copy.
const NOT_P1 := ["camera_1", "camera_2", "camera_3", "camera_4"]

## The second player's controller ("joy<n>", "" none) and the controllers routed for it.
var _p2_pad := ""
var _pads := []
## The actions there were when the controllers were routed (another plugin's copies come and go).
var _actions := -1


func _plugin_loaded() -> void:
	for action: String in DRIVE:
		var spec: Dictionary = DRIVE[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"]})
	for action: String in CAMERA:
		var spec: Dictionary = CAMERA[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"], "cosmetic": true})
	drive_opponent(_opponent_input, {"label": "Player 2", "stand_in": 1, "silhouette": load_image("player2.png"),
		"text": "Race a friend!]"})
	var keys := {}
	for action: String in CAMERA:
		keys[action] = CAMERA[action]["code"]
	set_split_screen("columns", keys)


## The Controls pages' Player 2 keys (p2_bindings.gd over the keyboard's source) and Player 2 buttons
## (over the controller plugin's; greyed without it).
func _menus_ready(menus: Menus) -> void:
	menus.add_control({"id": "split_screen.keys", "label": "Player 2 keys",
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			await menu.edit((load(path("p2_bindings.gd")) as GDScript).new(ControlsMenu.KeyBindings.new(game.input), game.input, "Player 2 keys"))
			return null})
	menus.add_control({"id": "split_screen.buttons", "label": "Player 2 buttons",
		"greyed": func() -> bool: return service("controller.rumble") == null,
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			var controller := service("controller.rumble")
			if controller == null:
				return null
			# made for each visit, so that they and the plugins do not hold each other
			var pads: Object = (load(controller.path("pad_bindings.gd")) as GDScript).new(controller)
			await menu.edit((load(path("p2_bindings.gd")) as GDScript).new(pads, game.input, "Player 2 buttons"))
			return null})


func _plugin_unloading() -> void:
	_p2_pad = ""  # the host takes the actions and the routes away
	_pads = []
	_actions = -1


## Each frame: each controller gives one player's actions only (again when the controllers, the
## actions or the option change): the second player's none of the player's that have a copy, every
## other one none of the copies (add_action's "mirrors": this plugin's and another's, such as boost's).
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
	if want == _p2_pad and pads == _pads and input.order.size() == _actions:
		return
	for pad: int in _pads:
		input.unroute_source("joy%d" % pad)
	_p2_pad = want
	_pads = pads
	_actions = input.order.size()
	var not_p1 := {}
	for action: String in NOT_P1:
		not_p1[action] = ""
	var not_p2 := {}
	for action: String in input.order:
		var of := str(input.actions[action].get("mirrors", ""))
		if of != "":
			not_p2[action] = ""
			not_p1[of] = ""
	for pad: int in pads:
		var source := "joy%d" % pad
		input.route_source(source, not_p1 if source == want else not_p2, info.id)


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
