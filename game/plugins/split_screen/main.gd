extends StuntsPlugin
## Split screen plugin (sim): the opponent menu's Player 2 drives the opponent's
## car (drive_opponent), drawn beside the player's view (split_view.gd).

## Player 2's driving actions and the input byte bit each sets (CarSim's).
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
## Player 1 cameras without a copy: never given by Player 2's controller.
const NOT_P1 := ["camera_1", "camera_2", "camera_3", "camera_4"]

## Player 2's picture: background (nearest palette colour) and ink index.
const HUMAN_BACK := Color(0.42, 0.0, 0.0)
const HUMAN_INK := 0
## Player 2's rumble [weak, strong, seconds] at a crash, a splash and the
## finish (by crash_state), as Player 1's (Controllers).
const END_RUMBLE := {1: [0.5, 1.0, 0.6], 2: [0.8, 0.3, 0.8], 3: [0.25, 0.0, 0.3]}
## Player 2's car each tick as Player 1's (Controllers): [weak, strong] pulses
## of CAR_PULSE seconds for walls, hard landings, skids and rough ground.
const CAR_PULSE := 0.1
const WALL_RUMBLE := Vector2(0.6, 0.2)
const LANDING_WEAK := 0.1
const LANDING_STRONG := Vector2(0.3, 0.9)
const LANDING_TICKS := 2
const SKID_RUMBLE := {1: Vector2(0.25, 0.0), 2: Vector2(0.4, 0.25), 3: Vector2(0.05, 0.0),
	4: Vector2(0.08, 0.2)}
const ROUGH_RUMBLE := {2: Vector2(0.05, 0.05), 4: Vector2(0.05, 0.05)}
const ROUGH_MPH := 60.0
## Seconds a crashed car waits before it respawns, with the respawn option on.
const RESPAWN_SECONDS := 3
## Tiles back a crashed car respawns, one more per crash before a new tile.
const BACK_TILES := 3
## Respawn points kept per car.
const TRAIL := 16
## World units the other car must be away from a respawn point.
const CLEAR := 300
## A driver picture's white frame and right-hand shadow, in pixels.
const FRAME := 2
const SHADOW := 2

## Player 2's controller ("joy<n>", "" none); the controllers last routed.
var _p2_pad := ""
var _pads := []
## Action count at the last routing (other plugins' copies come and go).
var _actions := -1
## This race's container (split_view.gd) as a WeakRef; null before the first.
var _split: WeakRef
## Each player's statistics, kept by the race's state copies.
var _stats := Stats.new()
## The counts as copy_stats last took them (not in state copies), {} before.
var _shown := {}
## The race now (_sim_reset), a WeakRef.
var _race: WeakRef
## Player 2's crash_state as _p2_rumble last saw it.
var _p2_end := 0
## The game_frame _p2_rumble last felt; a landing's strong motor, ticks left.
var _p2_frame := -1
var _p2_thump := Vector2.ZERO
## Player 2's car's landed_tick last felt.
var _p2_landed_seen := -1


## Counts beside RaceState's (whose top_speed is either car's, as the
## original's): p_ the player's, o_ Player 2's.
class Stats:
	extends RefCounted
	var two := false
	var p_top := 0
	var o_trav := 0
	var o_impact := 0
	var o_top := 0
	var o_jumps := 0
	var o_ground := false


func _plugin_loaded() -> void:
	for action: String in DRIVE:
		var spec: Dictionary = DRIVE[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"]})
	for action: String in CAMERA:
		var spec: Dictionary = CAMERA[action]
		game.input.add_action(action, {"label": spec["label"], "keys": spec["keys"], "pad": spec["pad"], "mirrors": spec["mirrors"], "cosmetic": true})
	drive_opponent(_opponent_input, {"stand_in": 1, "text": "Race a friend!]",
		"starts_race": true, "heard_as_player": true, "starts_swapped": true, "picture": _picture})
	set_race_container(_contain)
	register_sim_state(_stats)
	wrap_routine("update_car_speed", _count_speed)
	wrap_routine("update_grip", _ease_slide)
	wrap_routine("crash", _count_crash)
	game.input.set_player_label(1, "Player 1", info.id)
	# a split race's timers: each car's finish time as soon as it has finished
	game.views.replace("hud", func(view: TrackView, base: Callable) -> Hud:
		var hud: Hud = base.call(view)
		hud.finish_at_once = view.human_opponent()
		return hud, info.id)


## Split ("columns") when Player 2 drives the opponent's car, else null (alone).
func _contain(view: TrackView) -> Control:
	_split = null
	if not view.human_opponent():
		return null
	var keys := {}
	for action: String in CAMERA:
		keys[action] = CAMERA[action]["code"]
	var split: Control = (load(path("split_view.gd")) as GDScript).new(view, "columns", keys)
	_split = weakref(split)
	return split


## No chase camera (its panel settings are the race's) in a split race: mode 3
## instead, so C goes from 1 to 3 and F3 acts as F4.
func _camera_mode(mode: int, _seat: int) -> int:
	var split: Variant = _split.get_ref() if _split != null else null
	if mode == 2 and split != null and split.leader.race != null and split.leader.race.opponent != null and split.leader.race.opponent.human:
		return 3
	return mode


## Replay panel camera keys (race halted or replaying) set both halves alike.
func _camera_changed(camera: Dictionary) -> void:
	var split: Variant = _split.get_ref() if _split != null else null
	if split == null or (camera["mode"] == camera["from_mode"] and camera["dashboard"] == camera["from_dashboard"]):
		return
	var leader: TrackView = split.leader
	if leader.race != null and (leader.halted or leader.race.state.replaying):
		split.same_camera()


## Player 2 controls on the Controls page (p2_bindings.gd over PlayerBindings).
func _menus_ready(menus: Menus) -> void:
	menus.add_control({"id": "split_screen.rumble",
		"label": func() -> String:
			var state := "Off" if not bool(get_option("rumble", true)) else ("On" if _p2_off().is_empty() else "Some")
			return "Player 2 rumble: " + state,
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			await _rumble_menu(menu)
			return null}, "player_1")
	menus.add_control({"id": "split_screen.controls", "label": "Player 2 controls",
		"run": func(menu: ControlsMenu, _config: Dictionary) -> Variant:
			# made for each visit, so that it and the plugin do not hold each other
			await menu.edit((load(path("p2_bindings.gd")) as GDScript).new(PlayerBindings.new(game.input, game.controllers), game.input, "Player 2 controls"))
			return null})


func _plugin_unloading() -> void:
	_p2_pad = ""  # the host takes the actions, the routes and the race container away
	_split = null
	_pads = []
	_actions = -1


## Routes each controller to one player's actions ("mirrors" copies or not),
## the second one to Player 2's; redone when the controllers or actions change.
func _input_frame(input: InputRouter, _delta: float) -> void:
	_p2_light()
	_p2_rumble_switch()
	_p2_rumble()
	var pads := Input.get_connected_joypads()
	pads.sort()
	var want := "joy%d" % pads[1] if pads.size() > 1 else ""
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


## Player 2's controller lights in the opponent car's colour, or the car being
## picked for it, while Player 2 is picked on the opponent menu, else dark.
func _p2_light() -> void:
	var controllers: Controllers = game.controllers if game != null else null
	var menus: Menus = host.menus if host != null else null
	if controllers == null or menus == null:
		return
	var config := menus.config
	var colour := Color.BLACK
	if bool(config.get("human_opponent", false)) and int(config["opponent"]) != 0:
		var opp := str(config["opp_car"])
		colour = controllers.car_light(opp if opp != "" else str(config["car"]), int(config["opp_paint"]))
		var picked := controllers.picking_opponent
		if picked.size() == 2:
			colour = controllers.car_light(str(picked[0]), int(picked[1]))
	for pad: int in _pads:
		controllers.set_light(pad, colour if "joy%d" % pad == _p2_pad else null, info.id)


## The race's rumble kinds (Controllers.RUMBLE_KINDS) Player 2 switched off;
## kept in the undeclared option rumble_off.
func _p2_off() -> Array:
	var off: Variant = get_option("rumble_off", [])
	return (off as Array).duplicate() if off is Array else []


## Player 2's rumble on or off, then each kind, as Player 1's sub-menu; a
## kind switched on plays its rumble (_sample).
func _rumble_menu(menu: ControlsMenu) -> void:
	var initial := 0
	while true:
		var all := bool(get_option("rumble", true))
		var off := _p2_off()
		var text := "Player 2 rumble]}[All: %s]" % ("On" if all else "Off")
		var greyed := [0]
		for kind: String in Controllers.RUMBLE_KINDS:
			text += "[%s]" % menu.fit("%s: %s" % [Controllers.RUMBLE_KINDS[kind], "Off" if kind in off else "On"])
			greyed.append(0 if all else 1)
		text += "}[Done]"
		greyed.append(0)
		var pick := await Dialog.show(menu.screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		initial = pick
		var kinds := Controllers.RUMBLE_KINDS.keys()
		if pick < 0 or pick > kinds.size():
			return
		var r: Array = [0.3, 0.6, 0.3]
		var on: bool
		if pick == 0:
			on = not all
			set_option("rumble", on)
			_p2_rumble_switch()
		else:
			var kind: String = kinds[pick - 1]
			on = kind in off
			if on:
				off.erase(kind)
			else:
				off.append(kind)
			set_option("rumble_off", off)
			r = _sample(kind)
		if on and _p2_pad != "" and game.controllers != null:
			game.controllers.rumble(r[0], r[1], r[2], int(_p2_pad.trim_prefix("joy")))


## [weak, strong, seconds]: a kind's rumble as a drive plays it, half a second
## of a lasting one, a landing from halfway up.
static func _sample(kind: String) -> Array:
	match kind:
		"wall":
			return [WALL_RUMBLE.x, WALL_RUMBLE.y, 0.5]
		"landing":
			return [LANDING_WEAK, lerpf(LANDING_STRONG.x, LANDING_STRONG.y, 0.5), LANDING_TICKS * 0.05 + CAR_PULSE]
		"skid":
			return [SKID_RUMBLE[1].x, SKID_RUMBLE[1].y, 0.5]
		"ground":
			return [ROUGH_RUMBLE[2].x, ROUGH_RUMBLE[2].y, 0.5]
	var end: Variant = Controllers.END_KINDS.find_key(kind)
	return END_RUMBLE[end] if end != null else [0.3, 0.6, 0.3]


## Player 2's controller follows the undeclared option rumble (the Controls
## page's Player 2 rumble), not Rumble, which is then Player 1's.
func _p2_rumble_switch() -> void:
	var controllers: Controllers = game.controllers if game != null else null
	if controllers == null:
		return
	var on := bool(get_option("rumble", true))
	for pad: int in _pads:
		controllers.set_device_rumble(pad, on if "joy%d" % pad == _p2_pad else null, info.id)


## Player 2's controller rumbles as Player 1's does: at walls, hard landings,
## skids, rough ground, a crash, water and the finish, outside replays.
func _p2_rumble() -> void:
	var race: Race = _race.get_ref() if _race != null else null
	if race == null or not _stats.two or game == null or game.controllers == null:
		return
	if _p2_pad != "" and not race.state.replaying and race.state.game_frame != _p2_frame:
		_p2_frame = race.state.game_frame
		var r := _car_rumble(race.opponent)
		if r != Vector2.ZERO:
			game.controllers.rumble(r.x, r.y, CAR_PULSE, int(_p2_pad.trim_prefix("joy")))
	var kind := race.opponent.crash_state
	if kind == _p2_end:
		return
	_p2_end = kind
	if _p2_pad != "" and END_RUMBLE.has(kind) and not race.state.replaying \
			and not Controllers.END_KINDS[kind] in _p2_off():
		var r: Array = END_RUMBLE[kind]
		game.controllers.rumble(r[0], r[1], r[2], int(_p2_pad.trim_prefix("joy")))


## This tick's [weak, strong] for `car`, the strongest of each motor, without
## the kinds Player 2 switched off.
func _car_rumble(car: CarSim) -> Vector2:
	var landed := car.landed_tick >= 0 and car.landed_tick != _p2_landed_seen
	_p2_landed_seen = car.landed_tick
	if car.crash_state != 0:
		_p2_thump = Vector2.ZERO
		return Vector2.ZERO
	var off := _p2_off()
	var r := Vector2.ZERO
	if car.skid & 0x10 != 0 and not "wall" in off:
		r = r.max(WALL_RUMBLE)
	if landed and not "landing" in off:
		var t := clampf(inverse_lerp(0xFA, 0x5AEB, car.landed_fall), 0.0, 1.0)
		_p2_thump = Vector2(lerpf(LANDING_STRONG.x, LANDING_STRONG.y, t), LANDING_TICKS)
	if _p2_thump.y > 0:
		r = r.max(Vector2(LANDING_WEAK, _p2_thump.x))
		_p2_thump.y -= 1
	var rough := minf(absf(car.mph()) / ROUGH_MPH, 1.0)
	for surface: int in car.surface_whl:
		if car.skid & 6 != 0 and SKID_RUMBLE.has(surface) and not "skid" in off:
			r = r.max(SKID_RUMBLE[surface])
		if ROUGH_RUMBLE.has(surface) and not "ground" in off:
			r = r.max(ROUGH_RUMBLE[surface] * rough)
	return r


## Each start: Player 2's gearbox (a race option), the counts cleared.
func _sim_reset(race: Race) -> void:
	_stats.two = race.opponent != null and race.opponent.human
	if _stats.two:
		race.opponent.automatic = str(get_option("gears")) != "Manual"
	var respawns := _stats.two and bool(get_option("respawning"))
	race.player.respawns = respawns
	if race.opponent != null:
		race.opponent.respawns = respawns
	_stats.p_top = 0
	_stats.o_trav = 0
	_stats.o_impact = 0
	_stats.o_top = 0
	_stats.o_jumps = 0
	_stats.o_ground = race.opponent.on_ground if _stats.two else false
	_shown = {}
	_race = weakref(race)
	_p2_landed_seen = race.opponent.landed_tick if race.opponent != null else -1
	_p2_end = 0
	if respawns:
		for car: CarSim in [race.player, race.opponent]:
			car.data_of(info.id)["trail"] = [car.respawn_point()]
			car.data_of(info.id)["tile"] = _tile(car.position)
			car.data_of(info.id)["back"] = BACK_TILES


## A car that crashed RESPAWN_SECONDS ago goes back along its trail once the
## other car is clear. Player 2's impact speed is cleared, as the player's is.
func _sim_before_player(race: Race) -> void:
	if not _stats.two:
		return
	for car: CarSim in [race.player, race.opponent]:
		var waited := race.state.game_frame - car.crash_frame
		if not race.waits_respawn(car) or waited < RESPAWN_SECONDS * race.state.fps:
			continue
		var own := car.data_of(info.id)
		var trail: Array = own["trail"]
		var i := maxi(trail.size() - 1 - int(own["back"]), 0)
		var at: Vector3 = trail[i]["position"]
		var other := race.opponent if car == race.player else race.player
		if other.crash_state == 0 and Vector2(other.position.x - at.x, other.position.z - at.z).length() < CLEAR:
			continue
		if race.respawn(car, trail[i]):
			trail.resize(i + 1)
			own["tile"] = _tile(at)
			own["back"] = 1
			if car.is_opponent:
				_stats.o_impact = 0


## Adds a respawn point to each car's trail where it first drives on a new
## tile, on the ground and not sliding.
func _keep_trail(race: Race) -> void:
	for car: CarSim in [race.player, race.opponent]:
		if not car.respawns or car.crash_state != 0 or not car.on_ground or car.sliding:
			continue
		var own := car.data_of(info.id)
		var tile := _tile(car.position)
		if tile == own["tile"]:
			continue
		var trail: Array = own["trail"]
		trail.append(car.respawn_point())
		if trail.size() > TRAIL:
			trail.pop_front()
		own["tile"] = tile
		own["back"] = BACK_TILES


static func _tile(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x) >> 10, floori(at.z + CarSim.Z_OFFSET) >> 10)


## After Player 2's player_op: speed2 summed (update_gamestate's game_travDist),
## a jump counted at take-off (update_player_state's game_jumpCount).
func _sim_after_opponent(race: Race) -> void:
	if not _stats.two:
		return
	_keep_trail(race)
	var car := race.opponent
	_stats.o_trav += car.speed2
	if _stats.o_ground and not car.on_ground:
		_stats.o_jumps += 1
	_stats.o_ground = car.on_ground


## update_car_speed's end (loc_17FBF): each player's own top speed.
func _count_speed(car: CarSim, input: int, original: Callable) -> void:
	original.call(car, input)
	if not _stats.two:
		return
	if car.is_opponent:
		_stats.o_top = maxi(_stats.o_top, car.speed2)
	else:
		_stats.p_top = maxi(_stats.p_top, car.speed2)


## 2 players: update_grip's ease of a negative wheel_angle36 redone towards 0;
## the original's sar leaves -1..-15 for good, turning the car straight-wheeled.
func _ease_slide(car: CarSim, original: Callable) -> void:
	var before := car.wheel_angle36
	original.call(car)
	if not _stats.two or before >= 0 or not car.on_ground or car.angle_z != 0:
		return
	if car.wheel_angle36 == _s16(before * 15) >> 4:
		car.wheel_angle36 = -(_s16(-before * 15) >> 4)


static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v


## Player 2's impact speed, and the counts as copy_stats takes them (car not yet
## crashed, not an evaluation replay).
func _count_crash(car: CarSim, kind: int, why: String, original: Callable) -> void:
	var ran := car.crash_state == 0
	if ran and _stats.two and car.is_opponent and kind in [1, 2, 5]:
		_stats.o_impact = car.speed2
	original.call(car, kind, why)
	var race: Race = _race.get_ref() if _race != null else null
	if ran and _stats.two and race != null and not race.state.eval_replay:
		_shown = {"p_top": _stats.p_top, "o_trav": _stats.o_trav, "o_impact": _stats.o_impact,
			"o_top": _stats.o_top, "o_jumps": _stats.o_jumps, "o_penalty": race.opponent.guide.penalty}


## A 2-player evaluation: each player's statistics in a panel under "Player 1" /
## "Player 2" (the winner's " wins!"); no driver animation or table.
func _evaluation(shown: Dictionary, about: Dictionary) -> Dictionary:
	var race: Race = about["race"]
	if race == null or race.opponent == null or not race.opponent.human or _shown.is_empty():
		return shown
	var stats: Dictionary = about["stats"]
	var total := int(stats.get("total_finish", 0))
	var field_144 := int(stats.get("field_144", 0))
	var outcome := 2
	if field_144 == 0:
		if total != 0:
			outcome = 0
	elif total == 0 or field_144 < total:
		outcome = 1
	else:
		outcome = 0
	var lines := []
	_player_lines(lines, about, 0x0C, 1, outcome == 0, total, int(stats.get("penalty", 0)), int(stats.get("p_end_frame", 0)),
		int(stats.get("trav_dist", 0)), int(stats.get("impact_speed", 0)), int(_shown["p_top"]), int(stats.get("jump_count", 0)))
	_player_lines(lines, about, 0x69, 2, outcome == 1, field_144, int(_shown["o_penalty"]), int(stats.get("o_end_frame", 0)),
		int(_shown["o_trav"]), int(_shown["o_impact"]), int(_shown["o_top"]), int(_shown["o_jumps"]))
	shown["lines"] = lines
	shown["outcome"] = outcome
	shown["driver"] = false
	shown["table"] = false
	return shown


## One player's statistics as evaluation lines from row `y`, under its name.
func _player_lines(lines: Array, about: Dictionary, y: int, seat: int, won: bool, finish: int, pen: int, end_frame: int, trav: int, impact: int, top: int, jumps: int) -> void:
	var t: Callable = about["text"]
	var fps := int(about["fps"])
	var texts: Array[String] = [("Player %d wins!" if won else "Player %d") % seat]
	if finish != 0:
		texts.append(t.call("elt") + GameFont.format_time(finish - pen, fps, true))
		if pen != 0:
			texts.append(t.call("ppt") + GameFont.format_time(pen, fps, true))
	else:
		texts.append(t.call("elt") + t.call("dnf"))
	var average := 0
	if end_frame != 0:
		average = ((trav / end_frame) >> 8) & 0xFFFF
	texts.append(t.call("avs") + GameFont.pad_int(average, 3, false) + t.call("mph"))
	if impact != 0:
		texts.append(t.call("imp") + GameFont.pad_int(impact >> 8, 3, false) + t.call("mph"))
	texts.append(t.call("top") + GameFont.pad_int(top >> 8, 3, false) + t.call("mph"))
	if jumps != 0:
		texts.append(t.call("jum") + GameFont.pad_int(jumps, 3, false))
	for text in texts:
		lines.append([y, text])
		y += 10


## Player 2's input byte from its recorded action bits: accelerate before brake,
## left before right, as InputRouter.race_input.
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


## Player 2's menu picture: opp1's frame round dark red and a black head and
## shoulders; top left at `at`, or where a driver's stands when at.x < 0.
func _picture(wnd: Bitmap8, sdosel: ResFile, palette: PackedColorArray, at: Vector2i) -> void:
	var sprite := StuntsSprite.parse(sdosel.chunks["opp1"])
	var back := _nearest(palette, HUMAN_BACK)
	var w := sprite.width
	var h := sprite.height
	var inner := Rect2i(FRAME, FRAME, w - 2 * FRAME - SHADOW, h - 2 * FRAME)
	var cx := inner.position.x + inner.size.x / 2.0
	var top := float(inner.position.y)
	var iw := float(inner.size.x)
	var ih := float(inner.size.y)
	# head (round on screen: pixels are 1.2 times as tall as wide), neck, and as
	# shoulders the top of a squarish ellipse the frame's bottom cuts
	var head := Vector2(cx, top + ih * 0.37)
	var head_r := iw * 0.22
	var body := Vector2(cx, top + ih)
	var body_r := Vector2(iw * 0.46, ih * 0.38)
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			var p := Vector2(x + 0.5, y + 0.5)
			var in_head := pow((p.x - head.x) / head_r, 2) + pow((p.y - head.y) * 1.2 / head_r, 2) <= 1.0
			var in_neck := absf(p.x - cx) <= iw * 0.1 and p.y >= head.y and p.y <= top + ih * 0.64
			var in_body := pow(absf(p.x - body.x) / body_r.x, 4) + pow(absf(p.y - body.y) / body_r.y, 2.5) <= 1.0
			sprite.pixels[y * w + x] = HUMAN_INK if in_head or in_neck or in_body else back
	sprite.hires = null  # opp1's sharper picture is the driver's, not this one
	if at.x < 0:
		wnd.put_shape_transparent(sprite)
	else:
		wnd.put_transparent_at(sprite, at.x, at.y)


## The index of `palette`'s colour nearest `colour`.
static func _nearest(palette: PackedColorArray, colour: Color) -> int:
	var best := 0
	var best_d := INF
	for i in mini(palette.size(), 256):
		var c := palette[i]
		var d := Vector3(c.r - colour.r, c.g - colour.g, c.b - colour.b).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best
