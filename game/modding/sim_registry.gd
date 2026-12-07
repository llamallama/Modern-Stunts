class_name SimRegistry
extends RefCounted
## The race simulation's plugin registry (feature "sim"); empty, the race is the
## original's. docs/plugins/simulation.md has the API.

## Wire a routine as update_car_speed is: its CarSim call site, a SimPlugins var
## (resolve) and `wired` here. speed_steer_grip: player_op's and opponent_op's.
const SPEED_STEER_GRIP := {
	"update_car_speed": {
		"args": "car: CarSim, input: int", "returns": "void", "wired": true,
		"doc": "Runs the gear box and the gear lever's knob, and sets the speed from gravity, air, engine, or brakes. The original's update_car_speed (CarSim._update_speed).",
		"reads": "input (bit 1 accelerate, 2 brake, 0x10 / 0x20 manual shifts), speed, speed2, last_speed, currpm, current_gear, changing_gear, knob, knob_target, gear_timer, engine_limiter_timer, pseudo_gravity, on_ground, surface_whl[2..3], automatic, is_opponent, opponent_sped0, car (CarData: num_gears, gear_ratios, knob_points, idle / downshift / upshift / max_rpm, aero_table, braking_eff, idle_torque, torque_curve, mass), power_scale (set_power), brake_scale (set_brakes), backwards (set_backwards: the slope pulls the other way, no top speed), state.fps, state.top_speed",
		"writes": "speed, speed2, last_speed, last_rpm, currpm, current_gear, changing_gear, gear_ratio, gear_ratio_shr8, knob, knob_target, gear_timer, engine_limiter_timer, is_braking, is_accelerating, speed_diff, state.top_speed (player_op then copies last_rpm, speed, gear_ratio to state.residue_grip[0..2])",
	},
	"upd_statef20_from_steer_input": {
		"args": "car: CarSim, steer: int", "returns": "void", "wired": true,
		"doc": "Moves the steering wheel towards the pressed side, and back to the centre. `steer` is (input >> 2) & 3: 1 right, 2 left. The original's upd_statef20_from_steer_input (CarSim._update_steering).",
		"reads": "steer, steering_angle, speed2, state.fps (SteerTable.TABLE / TABLE_10)",
		"writes": "steering_angle",
	},
	"update_grip": {
		"args": "car: CarSim", "returns": "void", "wired": true,
		"doc": "Slows the car on grass, sets the grip that the turn demands against the grip the tyres give, turns the front wheels, and makes the car slide. The original's update_grip (CarSim._update_grip).",
		"reads": "on_ground, surface_whl, steering_angle, wheel_angle36, speed, speed2, car.grip, car.surface_grip, grip_scale (set_grip), heading_units, angle_z, backwards (set_backwards: the slide angle mirrors), crash_state, is_opponent, wheels.rot_z, wheels.body, track_map (the banked corners' elements), sliding (the opponent's is kept without a grip_scale), slip, skid",
		"writes": "front_wheel_angle, sliding, speed, speed2, demanded_grip, grip_sum, heading_units, slip, angle_z, wheel_angle36, skid",
	},
}
## crash_finish: update_crash_state, finish line, solid objects, signs, gate.
const CRASH_FINISH := {
	"crash": {
		"args": "car: CarSim, kind: int, why: String", "returns": "void", "wired": true,
		"doc": "Crashes the car or ends its race. `kind` is 1 a hit, 2 water, 3 the finish, 4 the player leaves, or 5 a hard hit that stops the car. The original's update_crash_state (CarSim.crash).",
		"reads": "kind, crash_state, is_opponent, speed2, heading_units, guide.penalty, state.game_frame, state.elapsed_time1, state.fps, state.end_kind",
		"writes": "crash_state, crash_why, speed, speed2, crash_frame, finish_frame, state.debris, state.sound_events, state.impact_speed, state.end_ticks, state.end_ticks_needed, state.end_kind, state.p_end_frame / o_end_frame, state.total_finish / field_144, state.stats",
	},
	"finish_check": {
		"args": "car: CarSim", "returns": "void", "wired": true,
		"doc": "After a lap, calls crash(3) once the car is ahead of the start tile's centre along track_angle. The player's check runs in TrackGuide.tail (the original's label 0x17771) in long words. The opponent's runs in opponent_op, cut to words (CarSim._finish_check).",
		"reads": "is_opponent, guide.crossings, the body position (wheels.body: car_posWorld1 >> 6), track_map.vm (track_angle, trackcenterpos, trackcenterpos2, startrow2, startcol2)",
		"writes": "through crash(3): crash_state, finish_frame and the race's end",
	},
	"hit_objects": {
		"args": "car: CarSim, other: CarSim (null without an opponent)", "returns": "void", "wired": true,
		"doc": "Checks the car against the other car, the tile's solid objects, its warning sign, and the start gate's posts. The end of the original's update_player_state (CarSim._hit_objects).",
		"reads": "wheels.body, wheels.rot_x / rot_z, heading_units, touching, car.collide_box, backwards (set_backwards: a sign's throw), track_map (objects_near, sign_tiles, signs, gate_tile, gate_posts), state.signs_hit, other",
		"writes": "touching, wheel_angle36, state.signs_hit, state.debris, the pose (wheels.undo_pose), crash; the car-car steps (walls_cars) for a touch",
	},
}
## wheels_planes: CarWheels' wheel pass, plane moves, suspension and landing.
const WHEELS_PLANES := {
	"wheel_pass": {
		"args": "w: CarWheels, i: int", "returns": "bool (a wall moved the wheels: the pass starts again)", "wired": true,
		"doc": "Moves one wheel: the track probe, a wall, a fall, or a wheel below the plane. CarWheels.move calls it for each wheel until one returns true. Its plane moves, plane crossings, and landings go through those routines. One wheel of the original's update_player_state pass (CarWheels._wheel_pass).",
		"reads": "w._wp[i], w._wprev[i], w.whl1[i], w._f0, w._e4, w._speed_scaled, w._wheel_ang[i], sim.wheel_fall[i], sim.backwards (set_backwards: the rear wheels fall faster), sim.state.fps, sim.track_map",
		"writes": "sim.surface_whl[i], w._wp, w._ip[i], sim.wheel_fall[i], w.stale_angle_used, crash, state.residue_opp (the rotation words)",
	},
	"plane_move": {
		"args": "w: CarWheels, plane: int, length: int, wheel_angle: int", "returns": "Vector3 (1/64 units)", "wired": true,
		"doc": "Gives a move of `length` along the car's direction, bent onto plane `plane` (-1 for the car's own tilt). CarWheels.move calls it with -1 for each moving wheel. _wheel_pass calls it for a wheel below the plane, and _cross_plane for the rest of a move. The original's plane_rotate_op (CarWheels._plane_move).",
		"reads": "plane, length, wheel_angle, sim.backwards (set_backwards: the move turns round), w._mat_unk, w._rot_x2, w._rot_z2, w._rot_y2, sim.track_map.planes",
		"writes": "nothing (the move it returns)",
	},
	"cross_plane": {
		"args": "w: CarWheels, i: int, hit: TrackMap.Hit, old_rel: Vector3, new_rel: Vector3", "returns": "void", "wired": true,
		"doc": "Moves a wheel that went from above the plane to below it to where it crossed, then the rest of the way along the plane (through plane_move). _wheel_pass calls it before push_out. The original's loc_15A30 (CarWheels._cross_plane).",
		"reads": "w._wp[i], w._wprev[i], sim.wheel_fall[i], w._speed_scaled, w._wheel_ang[i], hit.plane",
		"writes": "w._wp[i]",
	},
	"suspension": {
		"args": "w: CarWheels, ip: int, i: int", "returns": "int (the travel added to the wheel's height)", "wired": true,
		"doc": "Gives the wheel's suspension travel from its height above the plane. CarWheels.move calls it for each wheel after the passes, with ip = w._ip[i]. The original's carState_rc_op (CarWheels._suspension).",
		"reads": "ip, w.rc2[i], w.rc5[i]",
		"writes": "w.rc2[i], w.rc4[i], w.rc5[i]",
	},
	"land": {
		"args": "w: CarWheels, i: int", "returns": "void", "wired": true,
		"doc": "Handles a wheel on the plane: the sound bit of a hard landing, the crash of a fall that is too fast, and the end of the fall. _wheel_pass calls it when the wheel is on the plane, and at the end of its below-the-plane branch (CarWheels._land).",
		"reads": "sim.wheel_fall[i]",
		"writes": "sim.skid (0x20), crash(1), sim.landed_tick, sim.landed_fall, sim.wheel_fall[i] = 0, the landing event (sim.plugins.event)",
	},
}
## walls_cars: the wall crossing, the push out of a plane, car-car collisions.
const WALLS_CARS := {
	"wall": {
		"args": "w: CarWheels, hit: TrackMap.Hit, i: int", "returns": "bool (it stopped the wheels: the pass starts again)", "wired": true,
		"doc": "When a wheel crosses a wall line, every wheel is pushed off the wall, and the rest of the move slides along it. The car crashes above the angle's speed. The original's loc_1527C (CarWheels._wall).",
		"reads": "hit.wall_start, hit.wall_orientation, w.whl1[i], w._wp, w._wprev, w._speed_scaled, w.rot_x, w.rot_z, sim.heading_units, sim.backwards (set_backwards), sim.speed2",
		"writes": "w._wp (all four), sim.wheel_angle36, sim.skid (0x10), crash(1), state.residue_opp, the wall event",
	},
	"push_out": {
		"args": "w: CarWheels, i: int, hit: TrackMap.Hit, penalty: bool", "returns": "void", "wired": true,
		"doc": "Lifts a wheel that is still under the plane out along the plane's normal. `penalty` lifts it 6 more (CarWheels._push_out).",
		"reads": "w._wp[i], hit, sim.track_map",
		"writes": "w._wp[i]",
	},
	"touches": {
		"args": "car: CarSim, other: CarSim", "returns": "bool", "wired": true,
		"doc": "True when the two cars' turned collision boxes overlap. The original's car_car_coll_detect_maybe (CarSim._touches).",
		"reads": "both cars' body positions, wheels.rot_x / rot_z, heading_units, car.collide_box",
		"writes": "nothing",
	},
	"car_car_speed_adjust": {
		"args": "car: CarSim, other: CarSim", "returns": "bool (a hard impact: both crash)", "wired": true,
		"doc": "The car that ran into the other loses the speed difference, and each car's slide turns. True for a hard impact, which crashes both. The original's car_car_speed_adjust_maybe (CarSim._car_car_speed_adjust).",
		"reads": "both cars' speed2, heading_units and backwards (set_backwards)",
		"writes": "touching (both), speed2, speed (both), wheel_angle36 (both)",
	},
	"collides": {
		"args": "car: CarSim, p: Vector3i, box: Vector4, o: Vector3i", "returns": "bool", "wired": true,
		"doc": "True when the car at `p` touches an unturned box at `o`: an object, a sign, or a gate post. The original's car_car_coll_detect_maybe against an unturned box (CarSim._collides).",
		"reads": "p, box, o, car.collide_box, wheels.rot_x / rot_z, heading_units",
		"writes": "nothing",
	},
}
## The groups, in the order of the tick.
const GROUPS := {"speed_steer_grip": SPEED_STEER_GRIP, "crash_finish": CRASH_FINISH, "wheels_planes": WHEELS_PLANES, "walls_cars": WALLS_CARS}

## A number spec key's types.
const _NUMBER := [TYPE_INT, TYPE_FLOAT]
## An entity kind's spec keys and types (PluginHost.warn_spec warns otherwise).
const ENTITY_KEYS := {"radius": _NUMBER, "damage": _NUMBER, "ttl": _NUMBER, "once": [TYPE_BOOL, TYPE_INT],
	"ignore_owner": _NUMBER, "tick": [TYPE_CALLABLE], "hit": [TYPE_CALLABLE], "node": [TYPE_CALLABLE], "update": [TYPE_CALLABLE]}
## An attachment kind's spec keys and types.
const ATTACHMENT_KEYS := {"mount": [TYPE_VECTOR3I, TYPE_VECTOR3], "radius": _NUMBER, "damage": _NUMBER, "once": [TYPE_BOOL, TYPE_INT],
	"tick": [TYPE_CALLABLE], "hit": [TYPE_CALLABLE], "node": [TYPE_CALLABLE], "update": [TYPE_CALLABLE]}

var host: PluginHost
## Routine -> [[order, sequence, Callable, owner], ...], sorted.
var _layers := {}
var _sequence := 0
## Entity and attachment kinds: kind -> spec (with "owner").
var entity_kinds := {}
var attachment_kinds := {}
## [object, owner id]: plugin state the state copies keep.
var states: Array = []
## drive_opponent's {fn, owner, entry}, {} without.
var opponent_driver := {}


func _init(plugin_host: PluginHost = null) -> void:
	host = plugin_host


## Its group's table entry plus "group"; {} when there is none.
static func routine(routine_name: String) -> Dictionary:
	for group: String in GROUPS:
		if GROUPS[group].has(routine_name):
			var out: Dictionary = GROUPS[group][routine_name].duplicate()
			out["group"] = group
			return out
	return {}


static func routine_names() -> PackedStringArray:
	var out := PackedStringArray()
	for group: String in GROUPS:
		for routine_name: String in GROUPS[group]:
			out.append(routine_name)
	return out


## `fn` gets the plugin's SimApi, the routine's args, then the layer below.
func wrap(routine_name: String, fn: Callable, order := 0, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	var entry := routine(routine_name)
	if entry.is_empty():
		push_warning("%sno sim routine named \"%s\"; not joined." % [PluginHost.tag(owner), routine_name])
		return false
	if not entry["wired"]:
		push_warning("%ssim routine %s is not wired yet (group %s): it runs the original." % [PluginHost.tag(owner), routine_name, entry["group"]])
	var layers: Array = _layers.get(routine_name, []).duplicate()
	layers.append([order, _sequence, fn, owner])
	_sequence += 1
	layers.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	_layers[routine_name] = layers
	_mark(owner, "wraps the %s routine" % routine_name)
	return true


## False when `fn` is no layer of the routine.
func unjoin(routine_name: String, fn: Callable) -> bool:
	var layers: Array = _layers.get(routine_name, [])
	var kept := layers.filter(func(e: Array) -> bool: return e[2] != fn)
	if kept.size() == layers.size():
		return false
	if kept.is_empty():
		_layers.erase(routine_name)
	else:
		_layers[routine_name] = kept
	return true


## Everything `owner` registered; a running race keeps its own copy.
func remove_owner(owner: String) -> void:
	for routine_name in _layers.keys():
		_layers[routine_name] = _layers[routine_name].filter(func(e: Array) -> bool: return e[3] != owner)
		if _layers[routine_name].is_empty():
			_layers.erase(routine_name)
	for table: Dictionary in [entity_kinds, attachment_kinds]:
		for kind in table.keys():
			if table[kind].get("owner", "") == owner:
				table.erase(kind)
	states = states.filter(func(e: Array) -> bool: return e[1] != owner)
	if opponent_driver.get("owner", "") == owner:
		opponent_driver = {}


## The default with the layers over it; `sim_of`(owner) gives each layer's
## SimApi.
func resolve(routine_name: String, sim_of: Callable) -> Callable:
	var fn := Callable(self, "_default_" + routine_name)
	for layer: Array in _layers.get(routine_name, []):
		fn = _layer(layer[2], sim_of.call(layer[3]), fn)
	return fn


## `wrap` called with `sim` first and `below` last.
static func _layer(wrap: Callable, sim: RefCounted, below: Callable) -> Callable:
	return func(...args: Array) -> Variant: return wrap.callv([sim] + args + [below])


func routines_changed() -> bool:
	for routine_name: String in _layers:
		if not _layers[routine_name].is_empty():
			return true
	return false


## Kinds of RaceState.entities (SimPlugins.spawn); ENTITY_KEYS lists the spec.
func add_entity_kind(kind: String, spec: Dictionary, owner := "") -> bool:
	return _add_kind(entity_kinds, "entity", kind, spec, owner)


## Kinds of CarSim.attachments (SimPlugins.attach); `mount` is car-local world
## units, x right, y up, z forward.
func add_attachment_kind(kind: String, spec: Dictionary, owner := "") -> bool:
	return _add_kind(attachment_kinds, "attachment", kind, spec, owner)


func _add_kind(table: Dictionary, what: String, kind: String, spec: Dictionary, owner: String) -> bool:
	owner = PluginHost.owner_or(owner)
	if kind.is_empty() or table.has(kind):
		push_warning("%s%s kind %s %s; not added." % [PluginHost.tag(owner), what, kind, "is taken" if not kind.is_empty() else "has no name"])
		return false
	PluginHost.warn_spec(spec, ENTITY_KEYS if what == "entity" else ATTACHMENT_KEYS, "%s kind %s" % [what, kind], owner)
	var entry := spec.duplicate()
	entry["owner"] = owner
	table[kind] = entry
	_mark(owner, "adds the %s kind %s" % [what, kind])
	return true


func keeps_state(object: Object) -> bool:
	return states.any(func(e: Array) -> bool: return e[0] == object)


## StateCopy keeps `object`'s script variables, which must be plain values.
func register_state(object: Object, owner := "") -> void:
	owner = PluginHost.owner_or(owner)
	if keeps_state(object):
		return
	states.append([object, owner])
	_mark(owner, "keeps race state")


## `fn(sim: SimView) -> int` is the input byte each racing tick, built from
## the plugin bits, never the keys. One plugin at a time.
func drive_opponent(fn: Callable, owner := "", entry := {}) -> bool:
	owner = PluginHost.owner_or(owner)
	if not opponent_driver.is_empty() and opponent_driver["owner"] != owner:
		push_warning("%sthe opponent's car is driven by %s already; not taken." % [PluginHost.tag(owner), opponent_driver["owner"]])
		return false
	opponent_driver = {"fn": fn, "owner": owner, "entry": entry}
	_mark(owner, "drives the opponent's car")
	return true


func drives_opponent() -> bool:
	return not opponent_driver.is_empty()


## drive_opponent's menu entry with its defaults ({} without): text, stand_in,
## starts_race, heard_as_player, starts_swapped, picture
## (OpponentMenu.entry_picture).
func opponent_entry() -> Dictionary:
	if opponent_driver.is_empty():
		return {}
	var entry: Dictionary = {"text": "", "stand_in": 1, "starts_race": false, "heard_as_player": false, "starts_swapped": false}
	entry.merge(opponent_driver.get("entry", {}), true)
	entry["stand_in"] = clampi(int(entry["stand_in"]), 1, OpponentMenu.DRIVERS)
	return entry


## Null with nothing registered and no sim hook or sim_event: the vanilla race.
func for_race() -> SimPlugins:
	if not active():
		return null
	return SimPlugins.new(self)


func active() -> bool:
	return changes_race() or (host != null and host.joined("sim_event"))


## Not sim_event, which only notifies. With a change, EvalScreen saves the
## time in the .HIX.
func changes_race() -> bool:
	if routines_changed() or not entity_kinds.is_empty() or not attachment_kinds.is_empty() or not states.is_empty() or drives_opponent():
		return true
	if host == null:
		return false
	for hook: String in PluginHost.HOOKS:
		if PluginHost.HOOKS[hook].get("sim", false) and host.joined(hook):
			return true
	return false


## A callable that changes a value makes its plugin a sim plugin.
func filter_car(data: CarData, car_id: String, role: String) -> CarData:
	if host == null or not host.joined("car_data"):
		return data
	for entry: Array in host.hook_entries("car_data"):
		var fn: Callable = entry[0]
		if not fn.is_valid():
			continue
		var before := data.fingerprint()
		var out: Variant = fn.call(data, car_id, role)
		if out is CarData:
			data = out
		elif out != null:
			push_warning("%scar_data: returned %s, not a CarData; passed over." % [PluginHost.tag(entry[1]), type_string(typeof(out))])
		if data.mass == 0:
			push_warning("%scar_data: mass 0 for car %s; set to 1." % [PluginHost.tag(entry[1]), car_id])
			data.mass = 1
		if data.fingerprint() != before:
			_mark(entry[1], "changes the values of car %s" % car_id)
	return data


func clear() -> void:
	_layers = {}
	entity_kinds = {}
	attachment_kinds = {}
	states = []
	opponent_driver = {}


func _mark(owner: String, why: String) -> void:
	if host != null and owner != "":
		host.mark_sim(owner, why)


# --- speed_steer_grip defaults ---

func _default_update_car_speed(car: CarSim, input: int) -> void:
	car._update_speed(input)


func _default_upd_statef20_from_steer_input(car: CarSim, steer: int) -> void:
	car._update_steering(steer)


func _default_update_grip(car: CarSim) -> void:
	car._update_grip()


# --- crash_finish defaults ---

func _default_crash(car: CarSim, kind: int, why: String) -> void:
	car.crash(kind, why)


func _default_finish_check(car: CarSim) -> void:
	car._finish_check()


func _default_hit_objects(car: CarSim, other: CarSim) -> void:
	car._hit_objects(other)


# --- wheels_planes defaults ---

func _default_wheel_pass(w: CarWheels, i: int) -> bool:
	return w._wheel_pass(i)


func _default_plane_move(w: CarWheels, plane: int, length: int, wheel_angle: int) -> Vector3:
	return w._plane_move(plane, length, wheel_angle)


func _default_cross_plane(w: CarWheels, i: int, hit: TrackMap.Hit, old_rel: Vector3, new_rel: Vector3) -> void:
	w._cross_plane(i, hit, old_rel, new_rel)


func _default_suspension(w: CarWheels, ip: int, i: int) -> int:
	return w._suspension(ip, i)


func _default_land(w: CarWheels, i: int) -> void:
	w._land(i)


# --- walls_cars defaults ---

func _default_wall(w: CarWheels, hit: TrackMap.Hit, i: int) -> bool:
	return w._wall(hit, i)


func _default_push_out(w: CarWheels, i: int, hit: TrackMap.Hit, penalty: bool) -> void:
	w._push_out(i, hit, penalty)


func _default_touches(car: CarSim, other: CarSim) -> bool:
	return car._touches(other)


func _default_car_car_speed_adjust(car: CarSim, other: CarSim) -> bool:
	return car._car_car_speed_adjust(other)


func _default_collides(car: CarSim, p: Vector3i, box: Vector4, o: Vector3i) -> bool:
	return car._collides(p, box, o)
