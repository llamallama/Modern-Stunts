class_name SimRegistry
extends RefCounted
## The race simulation's plugin registry (not in the original; PluginHost.sim, feature "sim"): the
## ported routines of CarSim and CarWheels as named entries a plugin replaces or wraps, the kinds of
## race-wide entities (RaceState.entities: projectiles, oil slicks) and car attachments, plugin state
## objects the state copies keep (StateCopy), and the car_data filter. With nothing registered and no
## sim hook joined, for_race gives null and the race runs the original's routines by direct calls
## (vanilla, bit for bit). No flags or env vars.
##
## Routines (ROUTINES; one table per group): name -> {group, args, returns, reads, writes, wired}.
## Each has a default (_default_<name>: the port's own routine, called directly). A plugin's
##   replace(name, fn): fn takes the entry's args and returns its result; the original does not run.
##   wrap(name, fn, order): fn takes the entry's args then `original` (a Callable of the same args,
##     the layer below: the original or an earlier wrap) and returns the result, calling original or not.
## Layers by order, then the order joined: the first is closest to the original, each later one wraps
## it; a replace drops the layers below it (a warning when there are any). An entry not wired yet
## (wired false) takes the plugin's function and warns: it runs nothing until its group wires it.
## A replace or wrap makes the plugin a sim plugin. Routines run in the fixed tick: deterministic,
## integer arithmetic as the original's, no clock or unseeded randomness. They read and write the car
## (CarSim, or CarWheels with its `sim`) as the original's CARSTATE: the "reads" and "writes" below are
## the contract each entry keeps (a replacement writes what it lists, so the rest of the tick reads
## what it expects).
## Wiring an entry (the pattern of update_car_speed): its call site in CarSim / CarWheels calls
## `plugins.<name>.call(<args>)` when `plugins` (the car's SimPlugins) is not null, else the routine
## directly; SimPlugins has a Callable var of that name (resolve); `wired` true here.
##
## Entities (add_entity_kind) and attachments (add_attachment_kind): kinds with their defaults and
## callables (tick, hit, node); the race's instances are plain Dictionaries in RaceState.entities and
## CarSim.attachments, kept by the state copies (SimPlugins: spawn, attach and how they are stepped).
## State (register_state): objects whose script variables the state copies keep beside the race's
## (StateCopy), so a replay jump, a rewind and Restart put them back.
## A second player (drive_opponent): an entry after the six drivers in the opponent menu (OpponentMenu;
## gameconfig human_opponent) whose race has the opponent's car driven by a person (CarSim.human):
## player_op on the input byte the plugin's callable gives each racing tick from the race (its
## state.plugin_bits, so replays play it back), in opponent_op's place. A driver picked there races
## as the computer, as in the original.
##
## The order of one racing tick (Race.step; the start sequence and the wait at the line run none):
##   stage / routine                 cars           when
##   sim_before_player               -              each racing tick, the frame counted
##   update_car_speed                player         player_op (not for a crashed player at rest:
##                                                  player_op then returns before anything)
##   upd_statef20_from_steer_input   player only    player_op (the opponent steers in opponent_op)
##   update_grip                     player         player_op; called every tick, but off the ground
##                                                  (no wheel on a surface) it only clears
##                                                  front_wheel_angle and sliding
##   wheel_pass (per wheel, again    player         update_player_state (CarWheels.move); each pass
##     from wheel 0 when one                        may call plane_move, cross_plane, push_out, land
##     returns true), suspension                    and wall; suspension per wheel after the passes
##   hit_objects                     player         after the wheels (touches, car_car_speed_adjust,
##                                                  collides, crash); not in the intro's drive
##   finish_check                    player         TrackGuide.tail, after update_player_state
##   update_car_speed, update_grip,  opponent       opponent_op, in that order, then its finish_check
##     wheels as above, hit_objects
##   sim_after_opponent              -              after opponent_op (after player_op without one)
##   sim_after_camera                -              after the camera's follow step (sub_2298C)
##   grip countdown, entities,       -              tick_end, after the debris: CarSim.set_grip's
##     attachments, sim_tick_end                    ticks, then each entity's tick, move, contacts
##   sim_event                       -              this tick's events, then audio_carstate
## crash runs wherever a check fires (a wall, a landing, an object, the finish, the water).
##
## Skid and sliding (CarSim; the sound reads them after the tick, audio_carstate and audio_unk3):
##   skid (field_CF), bits   set by                                 sound
##     1     the engine runs  player_op / opponent_op each tick (0    the engine on (audio_op_unk) or
##                            for a crashed car that has stopped)    off (audio_function2) on a change
##     2     tyres on road    update_grip while sliding, not         the road skid (audio_op_unk5)
##                            crashed, some wheel on ROAD
##     4     tyres off road   the same with no wheel on ROAD         the off-road skid (audio_op_unk6)
##                                                                   (neither 2 nor 4: audio_op_unk7
##                                                                   stops the skid sound)
##     0x10  a wall           wall                                   the wall hit (audio_op_unk4)
##     0x20  a hard landing   land (a fall above 0xFA)               the landing bump (audio_op_unk3)
##   0x10 and 0x20 go out as a RaceState.SOUND_HIT event at the end of update_player_state.
##   sliding (car_slidingFlag): update_grip's demanded grip above the given grip (the player's; the
##   opponent's is kept, false, unless a plugin's set_grip scale is on: then it slides the same way,
##   not the original's); it makes the slip's speed loss and skid's 2 / 4, and the opponent never
##   advances its guide point on a sharp angle while it is set. slip (field_42) is the slide's cut
##   of the wheel angle, used up within update_grip; wheel_angle36 is the direction of travel off the
##   body's (eased back by 15/16 each grounded tick), angle_z the body's turn in a large slide.
##   A plugin making a car skid: CarSim.set_grip (a lower given grip: it slides when it turns), maybe
##   a turn of wheel_angle36 (a car-car hit does that), rather than faking the steering.

## speed_steer_grip: update_car_speed, upd_statef20_from_steer_input, update_grip (CarSim.player_op,
## opponent_op).
const SPEED_STEER_GRIP := {
	"update_car_speed": {
		"args": "car: CarSim, input: int", "returns": "void", "wired": true,
		"doc": "update_car_speed (CarSim._update_speed): gearbox, knob, speed from gravity, air, engine or brakes",
		"reads": "input (bit 1 accelerate, 2 brake, 0x10 / 0x20 manual shifts), speed, speed2, last_speed, currpm, current_gear, changing_gear, knob, knob_target, gear_timer, engine_limiter_timer, pseudo_gravity, on_ground, surface_whl[2..3], automatic, is_opponent, opponent_sped0, car (CarData: num_gears, gear_ratios, knob_points, idle / downshift / upshift / max_rpm, aero_table, braking_eff, idle_torque, torque_curve, mass), state.fps, state.top_speed",
		"writes": "speed, speed2, last_speed, last_rpm, currpm, current_gear, changing_gear, gear_ratio, gear_ratio_shr8, knob, knob_target, gear_timer, engine_limiter_timer, is_braking, is_accelerating, speed_diff, state.top_speed (player_op then copies last_rpm, speed, gear_ratio to state.residue_grip[0..2])",
	},
	"upd_statef20_from_steer_input": {
		"args": "car: CarSim, steer: int", "returns": "void", "wired": true,
		"doc": "upd_statef20_from_steer_input (CarSim._update_steering): the steering wheel towards the pressed side (steer: 1 right, 2 left, (input >> 2) & 3) and back",
		"reads": "steer, steering_angle, speed2, state.fps (SteerTable.TABLE / TABLE_10)",
		"writes": "steering_angle",
	},
	"update_grip": {
		"args": "car: CarSim", "returns": "void", "wired": true,
		"doc": "update_grip (CarSim._update_grip): grass slowdown, demanded against given grip, the front wheel angle, the slide",
		"reads": "on_ground, surface_whl, steering_angle, wheel_angle36, speed, speed2, car.grip, car.surface_grip, grip_scale (set_grip), heading_units, angle_z, crash_state, is_opponent, wheels.rot_z, wheels.body, track_map (the banked corners' elements), sliding (the opponent's is kept without a grip_scale), slip, skid",
		"writes": "front_wheel_angle, sliding, speed, speed2, demanded_grip, grip_sum, heading_units, slip, angle_z, wheel_angle36, skid",
	},
}
## crash_finish: update_crash_state, the start / finish line checks, the solid objects, signs and gate.
const CRASH_FINISH := {
	"crash": {
		"args": "car: CarSim, kind: int, why: String", "returns": "void", "wired": true,
		"doc": "update_crash_state (CarSim.crash): kind 1 hit, 2 water, 3 finish, 4 the player leaves, 5 a hard hit that stops the car",
		"reads": "kind, crash_state, is_opponent, speed2, heading_units, guide.penalty, state.game_frame, state.elapsed_time1, state.fps, state.end_kind",
		"writes": "crash_state, crash_why, speed, speed2, crash_frame, finish_frame, state.debris, state.sound_events, state.impact_speed, state.end_ticks, state.end_ticks_needed, state.end_kind, state.p_end_frame / o_end_frame, state.total_finish / field_144, state.stats",
	},
	"finish_check": {
		"args": "car: CarSim", "returns": "void", "wired": true,
		"doc": "the start / finish line after a lap (CarSim._finish_check: TrackGuide.tail 0x17771 for the player, opponent_op for the opponent, each its own word sizes): crash(3) once the car is ahead of the start tile's centre along track_angle",
		"reads": "is_opponent, guide.crossings, the body position (wheels.body: car_posWorld1 >> 6), track_map.vm (track_angle, trackcenterpos, trackcenterpos2, startrow2, startcol2)",
		"writes": "through crash(3): crash_state, finish_frame and the race's end",
	},
	"hit_objects": {
		"args": "car: CarSim, other: CarSim (null without an opponent)", "returns": "void", "wired": true,
		"doc": "the end of update_player_state (CarSim._hit_objects): the other car, the tile's solid objects, its warning sign, the start gate's posts",
		"reads": "wheels.body, wheels.rot_x / rot_z, heading_units, touching, car.collide_box, track_map (objects_near, sign_tiles, signs, gate_tile, gate_posts), state.signs_hit, other",
		"writes": "touching, wheel_angle36, state.signs_hit, state.debris, the pose (wheels.undo_pose), crash; the car-car steps (walls_cars) for a touch",
	},
}
## wheels_planes: CarWheels' wheel pass, the plane moves and crossings, the suspension, the landing.
const WHEELS_PLANES := {
	"wheel_pass": {
		"args": "w: CarWheels, i: int", "returns": "bool (a wall moved the wheels: the pass starts again)", "wired": true,
		"doc": "one wheel of update_player_state's pass (CarWheels._wheel_pass, called by CarWheels.move for each wheel until one returns true): probe, wall, fall, below the plane; its plane moves, crossing and landings go through those entries",
		"reads": "w._wp[i], w._wprev[i], w.whl1[i], w._f0, w._e4, w._speed_scaled, w._wheel_ang[i], sim.wheel_fall[i], sim.state.fps, sim.track_map",
		"writes": "sim.surface_whl[i], w._wp, w._ip[i], sim.wheel_fall[i], w.stale_angle_used, crash, state.residue_opp (the rotation words)",
	},
	"plane_move": {
		"args": "w: CarWheels, plane: int, length: int, wheel_angle: int", "returns": "Vector3 (1/64 units)", "wired": true,
		"doc": "plane_rotate_op (CarWheels._plane_move; called by CarWheels.move with -1 for each moving wheel, by _wheel_pass below the plane and by _cross_plane): a move of `length` along the car's direction bent onto plane `plane` (-1: the car's tilt)",
		"reads": "plane, length, wheel_angle, w._mat_unk, w._rot_x2, w._rot_z2, w._rot_y2, sim.track_map.planes",
		"writes": "nothing (the move it returns)",
	},
	"cross_plane": {
		"args": "w: CarWheels, i: int, hit: TrackMap.Hit, old_rel: Vector3, new_rel: Vector3", "returns": "void", "wired": true,
		"doc": "loc_15A30 (CarWheels._cross_plane; called by _wheel_pass for a wheel that went from above the plane to below it, before push_out): the wheel to where it crossed the plane, the rest along it (through plane_move)",
		"reads": "w._wp[i], w._wprev[i], sim.wheel_fall[i], w._speed_scaled, w._wheel_ang[i], hit.plane",
		"writes": "w._wp[i]",
	},
	"suspension": {
		"args": "w: CarWheels, ip: int, i: int", "returns": "int (the travel added to the wheel's height)", "wired": true,
		"doc": "carState_rc_op (CarWheels._suspension; called by CarWheels.move for each wheel after the passes, ip = w._ip[i]): the wheel's travel from its height above the plane",
		"reads": "ip, w.rc2[i], w.rc5[i]",
		"writes": "w.rc2[i], w.rc4[i], w.rc5[i]",
	},
	"land": {
		"args": "w: CarWheels, i: int", "returns": "void", "wired": true,
		"doc": "a wheel on the plane (CarWheels._land; called by _wheel_pass when the wheel is on the plane and at the end of the below-the-plane branch): a hard landing's sound bit, the too-fast fall's crash, the fall ended",
		"reads": "sim.wheel_fall[i]",
		"writes": "sim.skid (0x20), crash(1), sim.wheel_fall[i] = 0, the landing event (sim.plugins.event)",
	},
}
## walls_cars: the wall crossing, the push out of a plane, and the car-car collision steps.
const WALLS_CARS := {
	"wall": {
		"args": "w: CarWheels, hit: TrackMap.Hit, i: int", "returns": "bool (it stopped the wheels: the pass starts again)", "wired": true,
		"doc": "loc_1527C (CarWheels._wall): a wheel across a wall line, every wheel pushed off and slid along it, a crash above the angle's speed",
		"reads": "hit.wall_start, hit.wall_orientation, w.whl1[i], w._wp, w._wprev, w._speed_scaled, w.rot_x, w.rot_z, sim.heading_units, sim.speed2",
		"writes": "w._wp (all four), sim.wheel_angle36, sim.skid (0x10), crash(1), state.residue_opp, the wall event",
	},
	"push_out": {
		"args": "w: CarWheels, i: int, hit: TrackMap.Hit, penalty: bool", "returns": "void", "wired": true,
		"doc": "a wheel still under the plane lifted out along its normal (CarWheels._push_out; penalty: 6 more)",
		"reads": "w._wp[i], hit, sim.track_map",
		"writes": "w._wp[i]",
	},
	"touches": {
		"args": "car: CarSim, other: CarSim", "returns": "bool", "wired": true,
		"doc": "car_car_coll_detect_maybe (CarSim._touches): the two cars' turned boxes overlap",
		"reads": "both cars' body positions, wheels.rot_x / rot_z, heading_units, car.collide_box",
		"writes": "nothing",
	},
	"car_car_speed_adjust": {
		"args": "car: CarSim, other: CarSim", "returns": "bool (a hard impact: both crash)", "wired": true,
		"doc": "car_car_speed_adjust_maybe (CarSim._car_car_speed_adjust): speed lost by the difference, each car's slide turned",
		"reads": "both cars' speed2 and heading_units",
		"writes": "touching (both), speed2, speed (both), wheel_angle36 (both)",
	},
	"collides": {
		"args": "car: CarSim, p: Vector3i, box: Vector4, o: Vector3i", "returns": "bool", "wired": true,
		"doc": "car_car_coll_detect_maybe against an unturned box (CarSim._collides): objects, signs, gate posts",
		"reads": "p, box, o, car.collide_box, wheels.rot_x / rot_z, heading_units",
		"writes": "nothing",
	},
}
## The groups, in the order of the tick.
const GROUPS := {"speed_steer_grip": SPEED_STEER_GRIP, "crash_finish": CRASH_FINISH, "wheels_planes": WHEELS_PLANES, "walls_cars": WALLS_CARS}

var host: PluginHost
## Routine name -> [[order, sequence, Callable, owner id, replace], ...], sorted.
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


## The entry `routine` (its group's table entry with "group"), {} when there is none.
static func routine(routine_name: String) -> Dictionary:
	for group: String in GROUPS:
		if GROUPS[group].has(routine_name):
			var out: Dictionary = GROUPS[group][routine_name].duplicate()
			out["group"] = group
			return out
	return {}


## Every routine's name, in the groups' order.
static func routine_names() -> PackedStringArray:
	var out := PackedStringArray()
	for group: String in GROUPS:
		for routine_name: String in GROUPS[group]:
			out.append(routine_name)
	return out


## Routine `routine_name` replaced by `fn` (same args, returns its result), for plugin `owner`.
func replace(routine_name: String, fn: Callable, order := 0, owner := "") -> bool:
	return _join(routine_name, fn, order, owner, true)


## Routine `routine_name` wrapped by `fn` (its args, then the original as a Callable), for `owner`.
func wrap(routine_name: String, fn: Callable, order := 0, owner := "") -> bool:
	return _join(routine_name, fn, order, owner, false)


func _join(routine_name: String, fn: Callable, order: int, owner: String, is_replace: bool) -> bool:
	if owner.is_empty() and fn.get_object() is StuntsPlugin:
		owner = (fn.get_object() as StuntsPlugin).info.id
	owner = PluginHost.owner_or(owner)
	var entry := routine(routine_name)
	if entry.is_empty():
		push_warning("%sno sim routine named \"%s\"; not joined." % [_tag(owner), routine_name])
		return false
	if not entry["wired"]:
		push_warning("%ssim routine %s is not wired yet (group %s): it runs the original." % [_tag(owner), routine_name, entry["group"]])
	var layers: Array = _layers.get(routine_name, []).duplicate()
	layers.append([order, _sequence, fn, owner, is_replace])
	_sequence += 1
	layers.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	_layers[routine_name] = layers
	_mark(owner, "%s the %s routine" % ["replaces" if is_replace else "wraps", routine_name])
	return true


## Layer `fn` taken off routine `routine_name` (the others kept); false when it has no such layer.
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


## Plugin `owner` has a routine layer, an entity or attachment kind or a state object here.
func owns(owner: String) -> bool:
	for routine_name: String in _layers:
		if _layers[routine_name].any(func(e: Array) -> bool: return e[3] == owner):
			return true
	for table: Dictionary in [entity_kinds, attachment_kinds]:
		for kind: String in table:
			if table[kind].get("owner", "") == owner:
				return true
	if opponent_driver.get("owner", "") == owner:
		return true
	return states.any(func(e: Array) -> bool: return e[1] == owner)


## Takes plugin `owner`'s layers off every routine (its kinds and state stay, as registry entries do).
func remove_owner(owner: String) -> void:
	for routine_name in _layers.keys():
		_layers[routine_name] = _layers[routine_name].filter(func(e: Array) -> bool: return e[3] != owner)
		if _layers[routine_name].is_empty():
			_layers.erase(routine_name)


## Everything plugin `owner` registered gone (switched off, PluginHost.switch): its layers, its entity
## and attachment kinds, its state objects.
func unload_owner(owner: String) -> void:
	remove_owner(owner)
	for table: Dictionary in [entity_kinds, attachment_kinds]:
		for kind in table.keys():
			if table[kind].get("owner", "") == owner:
				table.erase(kind)
	states = states.filter(func(e: Array) -> bool: return e[1] != owner)
	if opponent_driver.get("owner", "") == owner:
		opponent_driver = {}


## Routine `routine_name` as the race calls it: the default, or the plugins' layers over it.
func resolve(routine_name: String) -> Callable:
	var fn := Callable(self, "_default_" + routine_name)
	var layers: Array = _layers.get(routine_name, [])
	for i in layers.size():
		var layer: Array = layers[i]
		if layer[4]:
			if i > 0:
				push_warning("%sreplaces sim routine %s over %d layer(s) below it, which no longer run." % [_tag(layer[3]), routine_name, i])
			fn = layer[2]
		else:
			fn = (layer[2] as Callable).bind(fn)
	return fn


## Some routine has a layer.
func routines_changed() -> bool:
	for routine_name: String in _layers:
		if not _layers[routine_name].is_empty():
			return true
	return false


## An entity kind (RaceState.entities; SimPlugins.spawn): spec {radius (world units, 0: never
## touches), damage (per contact), ttl (ticks, 0 forever), once (gone after its first contact),
## ignore_owner (ticks the car that spawned it passes through it, -1 always, 0 never),
## tick: Callable(entity: Dictionary, race: Race) each racing tick before it moves by its vel,
## hit: Callable(entity, car: CarSim, race[, owner: CarSim or null]) on each tick of a contact,
## node: Callable(entity) -> Node3D for the view (PluginViews places it each picture), update:
## Callable(entity, node: Node3D, frame: Dictionary) each picture once it is placed (a fade, a
## shrink: view only, the entity a read-only copy)}. A sim registration.
func add_entity_kind(kind: String, spec: Dictionary, owner := "") -> bool:
	return _add_kind(entity_kinds, "entity", kind, spec, owner)


## An attachment kind (CarSim.attachments; SimPlugins.attach): spec {mount: Vector3i (car-local world
## units: x right, y up, z forward), radius, damage, once (as an entity's, against the other cars),
## tick: Callable(attachment: Dictionary, car: CarSim, race: Race), hit: Callable(attachment, owner:
## CarSim, car: CarSim, race), node: Callable(attachment) -> Node3D drawn at the mount on the car,
## update: Callable(attachment, node: Node3D, frame: Dictionary) each picture, as an entity's}.
func add_attachment_kind(kind: String, spec: Dictionary, owner := "") -> bool:
	return _add_kind(attachment_kinds, "attachment", kind, spec, owner)


## The keys an entity kind's and an attachment kind's spec may have, and their types (warned
## otherwise, PluginHost.warn_spec).
const _NUMBER := [TYPE_INT, TYPE_FLOAT]
const ENTITY_KEYS := {"radius": _NUMBER, "damage": _NUMBER, "ttl": _NUMBER, "once": [TYPE_BOOL, TYPE_INT],
	"ignore_owner": _NUMBER, "tick": [TYPE_CALLABLE], "hit": [TYPE_CALLABLE], "node": [TYPE_CALLABLE], "update": [TYPE_CALLABLE]}
const ATTACHMENT_KEYS := {"mount": [TYPE_VECTOR3I, TYPE_VECTOR3], "radius": _NUMBER, "damage": _NUMBER, "once": [TYPE_BOOL, TYPE_INT],
	"tick": [TYPE_CALLABLE], "hit": [TYPE_CALLABLE], "node": [TYPE_CALLABLE], "update": [TYPE_CALLABLE]}


func _add_kind(table: Dictionary, what: String, kind: String, spec: Dictionary, owner: String) -> bool:
	owner = PluginHost.owner_or(owner)
	if kind.is_empty() or table.has(kind):
		push_warning("%s%s kind %s %s; not added." % [_tag(owner), what, kind, "is taken" if not kind.is_empty() else "has no name"])
		return false
	PluginHost.warn_spec(spec, ENTITY_KEYS if what == "entity" else ATTACHMENT_KEYS, "%s kind %s" % [what, kind], owner)
	var entry := spec.duplicate()
	entry["owner"] = owner
	table[kind] = entry
	_mark(owner, "adds the %s kind %s" % [what, kind])
	return true


## `object`'s script variables kept by the race's state copies (StateCopy) beside the race's own, in
## the order registered: plain values (numbers, vectors, arrays and dictionaries of them).
func register_state(object: Object, owner := "") -> void:
	owner = PluginHost.owner_or(owner)
	for entry: Array in states:
		if entry[0] == object:
			return
	states.append([object, owner])
	_mark(owner, "keeps race state")


## The opponent's car driven by a second player: `fn`(race: Race) -> int gives its input byte for
## each racing tick (CarSim's bits: 1 accelerate, 2 brake, 4 right, 8 left, 0x10 / 0x20 shifts),
## read from race.state.plugin_bits, never the keys. `entry` is the opponent menu's for it: {"label"
## (its name), "text" (its description, "]" between lines), "stand_in" (the driver
## 1-6 a .RPL names for it, default 1), "starts_race" (its input starts a waiting race as the
## player's does, default false), "heard_as_player" (its car heard from the player's position, as
## loud, default false)}. One plugin at a time (false, with a warning, when another
## has it). A sim registration.
func drive_opponent(fn: Callable, owner := "", entry := {}) -> bool:
	owner = PluginHost.owner_or(owner)
	if not opponent_driver.is_empty() and opponent_driver["owner"] != owner:
		push_warning("%sthe opponent's car is driven by %s already; not taken." % [_tag(owner), opponent_driver["owner"]])
		return false
	opponent_driver = {"fn": fn, "owner": owner, "entry": entry}
	_mark(owner, "drives the opponent's car")
	return true


## A plugin drives the opponent's car (drive_opponent).
func drives_opponent() -> bool:
	return not opponent_driver.is_empty()


## The opponent menu's entry for the second player (drive_opponent's, with its defaults); {} without.
func opponent_entry() -> Dictionary:
	if opponent_driver.is_empty():
		return {}
	var entry: Dictionary = {"label": "", "text": "", "stand_in": 1, "starts_race": false, "heard_as_player": false}
	entry.merge(opponent_driver.get("entry", {}), true)
	entry["stand_in"] = clampi(int(entry["stand_in"]), 1, OpponentMenu.DRIVERS)
	return entry


## The race's plugin side (SimPlugins), or null with nothing registered and no sim hook or sim_event
## joined: the vanilla race.
func for_race() -> SimPlugins:
	if not active():
		return null
	return SimPlugins.new(self)


## Anything for the race: a routine layer, a kind, a state, the opponent's driver, a sim hook or sim_event joined.
func active() -> bool:
	return changes_race() or (host != null and host.joined("sim_event"))


## Something that can change the race, whoever registered it: a routine layer, a kind, a state or a
## sim hook joined or the opponent's driver (not sim_event, which only notifies). EvalScreen: no high score then.
func changes_race() -> bool:
	if routines_changed() or not entity_kinds.is_empty() or not attachment_kinds.is_empty() or not states.is_empty() or drives_opponent():
		return true
	if host == null:
		return false
	for hook: String in PluginHost.HOOKS:
		if PluginHost.HOOKS[hook].get("sim", false) and host.joined(hook):
			return true
	return false


## The car_data filter for a race's car (`role` "player" or "opponent"): `data` through each
## callable; one that changes a value makes its plugin a sim plugin. Returns the values to race with.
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
			push_warning("%scar_data: returned %s, not a CarData; passed over." % [_tag(entry[1]), type_string(typeof(out))])
		if data.fingerprint() != before:
			_mark(entry[1], "changes the values of car %s" % car_id)
	return data


## Everything let go (PluginHost.shutdown).
func clear() -> void:
	_layers = {}
	entity_kinds = {}
	attachment_kinds = {}
	states = []
	opponent_driver = {}


func _mark(owner: String, why: String) -> void:
	if host != null and owner != "":
		host.mark_sim(owner, why)


static func _tag(owner: String) -> String:
	return "[%s] " % owner if owner != "" else ""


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
