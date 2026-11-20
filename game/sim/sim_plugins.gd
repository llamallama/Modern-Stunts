class_name SimPlugins
extends RefCounted
## A race's plugin side (not in the original): made by SimRegistry.for_race only when a plugin
## registered something for the simulation or joined a sim hook or sim_event; otherwise Race, CarSim,
## CarWheels and TrackMap hold null and call the original's routines directly (vanilla: a null check
## at each place below, nothing allocated). It holds no race (Race passes itself), so nothing here
## keeps a race alive. No flags or env vars.
##
## Routines: one Callable var per SimRegistry routine (resolve: the default or the plugins' layers),
## called by the wired call sites with the entry's args.
## Stages (Race.step, racing ticks only, not the start sequence or the wait at the start line):
## before_player, after_opponent, after_camera, tick_end, each running its PluginHost CALL hook
## (sim_before_player ...); tick_end first steps the entities and attachments and finds their contacts
## with the cars, then runs sim_tick_end, then gives this tick's events to sim_event. reset (init_game_state,
## Race._reset) runs sim_reset after the cars' own reset.
## Entities (spawn): Dictionaries in RaceState.entities {id, kind, pos: Vector3i (world units, the
## original's axes), vel: Vector3i (per tick), radius, damage, ttl, once, owner (the car that spawned
## it: 0 the player, 1 the opponent, -1 none; owner_of), ignore_owner (ticks its owner passes through
## it, counted down after each step's contacts; -1 always), data: {}}; attachments
## (attach): Dictionaries in CarSim.attachments {id, kind, mount: Vector3i (car-local world units: x
## right, y up, z forward), radius, damage, once, data: {}}. Both are kept by the state copies (so a
## plugin finds them again by id, never by a Dictionary kept from an earlier tick). A contact: an
## entity within its radius plus the car's bounding radius (collide_box.w) of a car's body, or an
## attachment's mount point that of another car's: the kind's hit callable (an entity's with its
## owner's CarSim, or null, as a 4th argument when it takes one), the damage added to CarSim.damage,
## the events, then a `once` one goes.
## A driven opponent (SimRegistry.drive_opponent): attach_to makes the opponent's car human (CarSim) and
## opponent_input gives its byte for each racing tick; its entry's starts_race and heard_as_player
## options (opponent_starts_race: Race.starts_race; opponent_heard_as_player: Sound).
## Grip (CarSim.set_grip): tick_end counts a car's grip_ticks down and puts grip_back at the end.
## Queries for placing things (build_track_object keeps nothing between calls, so a query changes no
## later probe): surface_at (the road under a point: surface, height, plane), on_road (a point put on
## it), body_height (the car's body above its wheels). In the sim (a tick, a hook, sim_reset) they run
## the track_point hook and plugin pieces' point callables as the wheels' probes do; from the view
## pass hooks false, so no plugin's code runs at the picture rate (the surface then is the track's
## own, a plugin piece's its stand-in's, without the hook's or the piece's changes).
## Events (EVENTS): read-only Dictionaries {kind, car (0 the player, 1 the opponent, -1 none), tick, ...}
## kept for the tick in `events` (the view and sound side read them after the tick) and given to the
## sim_event hook at its end. They only notify: the race is the same with or without listeners.
## The hooks' callables, like the routines, are those joined when the race was made (SIM_HOOKS): a
## plugin that fails or joins in the race changes the next race, never this one (its replay records
## the plugins at its start).

## Event kinds and their keys besides kind, car, tick.
const EVENTS := {
	"crash": "crash_kind (1 hit, 2 water, 5 a hard hit), why, speed (speed2 at the crash: the impact speed)",
	"finish": "frame (the finish time in ticks, the player's with the penalty)",
	"wall": "wheel, speed (speed2)",
	"landing": "wheel, fall (car_rc1 before it ends; above 0xFA the original's landing sound)",
	"opponent_near": "shown (bool), side (state.field_45E: 1 or 2, 0 hidden)",
	"penalty": "added (ticks), total",
	"piece": "piece (TrackGuide.piece_now, the path piece entered), from",
	"contact": "source (\"entity\" or \"attachment\"), source_kind, source_id, owner (the attachment's car, an entity's owner; 0 or 1, absent for none)",
	"damage": "amount, total (CarSim.damage), source, source_kind, source_id",
}

## The hooks whose callables are taken when the race is made.
const SIM_HOOKS := ["sim_reset", "sim_before_player", "sim_after_opponent", "sim_after_camera", "sim_tick_end", "track_point", "sim_event"]

var registry: SimRegistry
var host: PluginHost
## This tick's events (cleared as the tick starts).
var events: Array = []
## Hooks joined when the race was made (the others are not called at all).
var track_point_on := false
var _events_on := false
## Per car (player first): the guide's penalty and piece after the last tick, for their events; the
## opponent near flag.
var _last_penalty := PackedInt32Array([0, 0])
var _last_piece := PackedInt32Array([0, 0])
var _last_near := 0
## Plugin state objects the state copies keep (SimRegistry.register_state).
var state_objects: Array = []
## SIM_HOOKS' entries ([Callable, owner id], PluginHost.hook_entries) when the race was made.
var _hook_entries := {}
## Counts the resets and state copies put back (resync): the ids of entities and attachments may be
## given again after one (RaceState.entity_serial goes back), so PluginViews makes its nodes anew.
var generation := 0
## SimRegistry.drive_opponent's callable, invalid without.
var _opponent_driver := Callable()

# --- speed_steer_grip routines ---
var update_car_speed: Callable
var upd_statef20_from_steer_input: Callable
var update_grip: Callable
# --- crash_finish routines ---
var crash: Callable
var finish_check: Callable
var hit_objects: Callable
# --- wheels_planes routines ---
var wheel_pass: Callable
var plane_move: Callable
var cross_plane: Callable
var suspension: Callable
var land: Callable
# --- walls_cars routines ---
var wall: Callable
var push_out: Callable
var touches: Callable
var car_car_speed_adjust: Callable
var collides: Callable
## The driven opponent's entry options (SimRegistry.drive_opponent): its input starts a waiting race,
## its car is heard from the player's position.
var opponent_starts_race := false
var opponent_heard_as_player := false


func _init(sim_registry: SimRegistry) -> void:
	registry = sim_registry
	host = registry.host
	for routine_name in SimRegistry.routine_names():
		set(routine_name, registry.resolve(routine_name))
	for entry: Array in registry.states:
		state_objects.append(entry[0])
	if registry.drives_opponent():
		_opponent_driver = registry.opponent_driver["fn"]
		var entry := registry.opponent_entry()
		opponent_starts_race = bool(entry["starts_race"])
		opponent_heard_as_player = bool(entry["heard_as_player"])
	for hook_name: String in SIM_HOOKS:
		_hook_entries[hook_name] = host.hook_entries(hook_name) if host != null else []
	track_point_on = not _hook_entries["track_point"].is_empty()
	_events_on = not _hook_entries["sim_event"].is_empty()


## Race.set_plugins: the race's objects point here.
func attach_to(race: Race) -> void:
	race.plugins = self
	race.state.plugins = self
	for car in race.cars:
		car.plugins = self
	if race.opponent != null and race.human_opponent and _opponent_driver.is_valid():
		race.opponent.human = true
		race.player.guide.own_tile = true
		race.opponent.guide.own_tile = true
	if race.map != null:
		race.map.plugins = self if track_point_on else null


## The second player's input byte for this tick (Race.step), 0 when its callable gives none.
func opponent_input(race: Race) -> int:
	var out: Variant = _opponent_driver.call(race) if _opponent_driver.is_valid() else 0
	return int(out) & 0xFF if out is int else 0


# --- stages (Race.step) ---

func begin_tick() -> void:
	events.clear()


func before_player(race: Race) -> void:
	_call("sim_before_player", [race])


func after_opponent(race: Race) -> void:
	if race.state.opponent_near != _last_near:
		_last_near = race.state.opponent_near
		event("opponent_near", null, {"shown": _last_near != 0, "side": _last_near}, race.state.game_frame)
	_call("sim_after_opponent", [race])


func after_camera(race: Race) -> void:
	_call("sim_after_camera", [race])


func tick_end(race: Race) -> void:
	for car in race.cars:
		if car.grip_ticks > 0:
			car.grip_ticks -= 1
			if car.grip_ticks == 0:
				car.grip_scale = car.grip_back
	_step_entities(race)
	_step_attachments(race)
	for i in race.cars.size():
		var car := race.cars[i]
		if car.guide.penalty != _last_penalty[i]:
			event("penalty", car, {"added": car.guide.penalty - _last_penalty[i], "total": car.guide.penalty})
			_last_penalty[i] = car.guide.penalty
		if car.guide.piece_now != _last_piece[i]:
			event("piece", car, {"piece": car.guide.piece_now, "from": _last_piece[i]})
			_last_piece[i] = car.guide.piece_now
	_call("sim_tick_end", [race])
	flush()


## This tick's events to the sim_event hook (also after a start sequence tick).
func flush() -> void:
	if not _events_on:
		return
	for e: Dictionary in events:
		_call("sim_event", [e])


## init_game_state (Race._reset): the change trackers from the race as it is, then sim_reset.
func reset(race: Race) -> void:
	events.clear()
	resync(race)
	_call("sim_reset", [race])


## Hook `hook_name`'s callables taken when the race was made, called with `args`, each as its plugin's
## code (PluginHost.acting), as PluginHost.call_hook calls them.
func _call(hook_name: String, args: Array) -> void:
	for entry: Array in _hook_entries[hook_name]:
		var fn: Callable = entry[0]
		if fn.is_valid():
			var was := PluginHost.acting
			PluginHost.acting = entry[1]
			fn.callv(args)
			PluginHost.acting = was


## After a state copy is put back (StateCopy.restore): the change trackers from the race as it is
## now, so the jump itself makes no event.
func resync(race: Race) -> void:
	generation += 1
	_last_near = race.state.opponent_near
	for i in mini(race.cars.size(), 2):
		_last_penalty[i] = race.cars[i].guide.penalty
		_last_piece[i] = race.cars[i].guide.piece_now


## TrackMap.probe3's result for a point, through the track_point hook.
func track_point(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i) -> void:
	_call("track_point", [hit, pos, prev])


## A sim event of `kind` for `car` (null: none, with `tick`) with `data` (EVENTS), this tick.
func event(kind: String, car: CarSim, data := {}, tick := -1) -> void:
	var e := data.duplicate()
	e["kind"] = kind
	e["car"] = -1 if car == null else (1 if car.is_opponent else 0)
	e["tick"] = car.state.game_frame if car != null else tick
	e.make_read_only()
	events.append(e)


# --- entities and attachments ---

## A new entity of `kind` (SimRegistry.add_entity_kind) at `pos` moving by `vel` each tick, spawned
## by car `owner` (null: none); `extra` overrides its kind's defaults (radius, damage, ttl, once,
## ignore_owner) or adds keys. Returns it (as it is this tick: the state copies make new Dictionaries).
func spawn(race: Race, kind: String, pos: Vector3i, vel := Vector3i.ZERO, extra := {}, owner: CarSim = null) -> Dictionary:
	var spec: Dictionary = registry.entity_kinds.get(kind, {})
	if spec.is_empty():
		push_warning("SimPlugins: no entity kind %s; not spawned." % kind)
		return {}
	race.state.entity_serial += 1
	var e := {"id": race.state.entity_serial, "kind": kind, "pos": pos, "vel": vel,
		"radius": int(spec.get("radius", 0)), "damage": int(spec.get("damage", 0)), "ttl": int(spec.get("ttl", 0)),
		"once": bool(spec.get("once", false)), "owner": _car_index(owner), "ignore_owner": int(spec.get("ignore_owner", 0)), "data": {}}
	e.merge(extra, true)
	race.state.entities.append(e)
	return e


## Entity `e`'s owner (the car that spawned it), null for none.
static func owner_of(race: Race, e: Dictionary) -> CarSim:
	var i := int(e.get("owner", -1))
	return race.cars[i] if i >= 0 and i < race.cars.size() else null


static func _car_index(car: CarSim) -> int:
	return -1 if car == null else (1 if car.is_opponent else 0)


## The road under `pos` (world units, the original's axes; its y picks the level on a bridge or an
## elevated road: give a point at or a little above the road, such as a car's body): surface
## (TrackMap.ROAD, DIRT, ICE, GRASS, WATER; the track_point hook's result), height (the plane's height
## at pos.x, pos.z, world units), above (pos's height above the plane along its normal), plane (the
## plane index, 4 per plane), wall (the wall index, -1 none). Level ground at height 0 without a track.
## `hooks`: run the track_point hook and plugin pieces' point callables (the sim; false from the view).
static func surface_at(race: Race, pos: Vector3i, hooks := true) -> Dictionary:
	var map := race.map
	if map == null:
		return {"surface": TrackMap.ROAD, "height": 0, "above": pos.y, "plane": 0, "wall": TrackMap.NO_WALL}
	var hit := map.probe3(pos, pos, hooks)
	return {"surface": hit.surface, "height": floori(map.ground_height(hit, pos.x, pos.z)),
		"above": map.height_above(hit, pos.x, pos.y, pos.z), "plane": hit.plane, "wall": hit.wall}


## `pos` put down (or up) onto the road under it (surface_at's height), `lift` world units above;
## `hooks` as surface_at's.
static func on_road(race: Race, pos: Vector3i, lift := 0, hooks := true) -> Vector3i:
	return Vector3i(pos.x, int(surface_at(race, pos, hooks)["height"]) + lift, pos.z)


## How far car `car`'s body (car_posWorld1 >> 6, what _pos64, mount_point and the contacts use) is
## above its wheels' contact points (their mean height), world units.
static func body_height(car: CarSim) -> int:
	var w := car.wheels
	var sum := w.whl1[0].y + w.whl1[1].y + w.whl1[2].y + w.whl1[3].y
	return (floori(w.body.y) >> 6) - floori(sum / 4.0)


## The entity with id `id`, {} when gone.
func entity(race: Race, id: int) -> Dictionary:
	for e: Dictionary in race.state.entities:
		if int(e["id"]) == id:
			return e
	return {}


func remove_entity(race: Race, id: int) -> void:
	var list := race.state.entities
	for i in list.size():
		if int(list[i]["id"]) == id:
			list.remove_at(i)
			return


## A new attachment of `kind` on `car` at its kind's mount (or extra's); returns it.
func attach(car: CarSim, kind: String, extra := {}) -> Dictionary:
	var spec: Dictionary = registry.attachment_kinds.get(kind, {})
	if spec.is_empty():
		push_warning("SimPlugins: no attachment kind %s; not attached." % kind)
		return {}
	car.state.entity_serial += 1
	var a := {"id": car.state.entity_serial, "kind": kind, "mount": spec.get("mount", Vector3i.ZERO) as Vector3i,
		"radius": int(spec.get("radius", 0)), "damage": int(spec.get("damage", 0)), "once": bool(spec.get("once", false)), "data": {}}
	a.merge(extra, true)
	car.attachments.append(a)
	return a


func detach(car: CarSim, id: int) -> void:
	for i in car.attachments.size():
		if int(car.attachments[i]["id"]) == id:
			car.attachments.remove_at(i)
			return


## Attachment `a`'s mount point in world units (the original's axes), as the car stands now.
static func mount_point(car: CarSim, a: Dictionary) -> Vector3i:
	var m := Mat14.rot_zxy(-car.wheels.rot_z, -car.wheels.rot_x, car.heading_units, 0)
	return Mat14.mul_vector(a["mount"] as Vector3i, m) + car._pos64()


## Each entity there when the step begins, in order, once (one spawned during the step waits for
## the next tick; one removed before its turn is passed over): its tick, its move, its contacts, its ttl.
func _step_entities(race: Race) -> void:
	var list := race.state.entities
	if list.is_empty():
		return
	for e: Dictionary in list.duplicate():
		if _index_of(list, e) < 0:
			continue  # removed by an earlier one's tick or contact
		var spec: Dictionary = registry.entity_kinds.get(e["kind"], {})
		var tick: Variant = spec.get("tick")
		if tick is Callable and (tick as Callable).is_valid():
			(tick as Callable).call(e, race)
		if _index_of(list, e) < 0:
			continue  # its tick removed it
		e["pos"] = (e["pos"] as Vector3i) + (e["vel"] as Vector3i)
		var gone := false
		var passes := int(e.get("owner", -1)) if int(e.get("ignore_owner", 0)) != 0 else -1
		if int(e["radius"]) > 0:
			for car in race.cars:
				if passes >= 0 and _car_index(car) == passes:
					continue  # its owner passes through it for now
				if _near(e["pos"], car._pos64(), int(e["radius"]) + int(car.car.collide_box.w)):
					_contact(race, e, "entity", spec, car, null)
					if bool(e["once"]):
						gone = true
						break
		if int(e.get("ignore_owner", 0)) > 0:
			e["ignore_owner"] = int(e["ignore_owner"]) - 1
		if not gone and int(e["ttl"]) > 0:
			e["ttl"] = int(e["ttl"]) - 1
			gone = int(e["ttl"]) == 0
		if gone:
			var at := _index_of(list, e)
			if at >= 0:
				list.remove_at(at)


## Each car's attachments as _step_entities steps the entities: those there when the step begins,
## each once.
func _step_attachments(race: Race) -> void:
	for car in race.cars:
		var list := car.attachments
		for a: Dictionary in list.duplicate():
			if _index_of(list, a) < 0:
				continue
			var spec: Dictionary = registry.attachment_kinds.get(a["kind"], {})
			var tick: Variant = spec.get("tick")
			if tick is Callable and (tick as Callable).is_valid():
				(tick as Callable).call(a, car, race)
			if _index_of(list, a) < 0:
				continue
			var gone := false
			if int(a["radius"]) > 0:
				var at := mount_point(car, a)
				for other in race.cars:
					if other != car and _near(at, other._pos64(), int(a["radius"]) + int(other.car.collide_box.w)):
						_contact(race, a, "attachment", spec, other, car)
						if bool(a["once"]):
							gone = true
							break
			if gone:
				var i := _index_of(list, a)
				if i >= 0:
					list.remove_at(i)


## Where `thing` (this very Dictionary) is in `list`, -1 when it is not.
static func _index_of(list: Array, thing: Dictionary) -> int:
	for i in list.size():
		if is_same(list[i], thing):
			return i
	return -1


func _contact(race: Race, source: Dictionary, what: String, spec: Dictionary, car: CarSim, owner: CarSim) -> void:
	var hit: Variant = spec.get("hit")
	if hit is Callable and (hit as Callable).is_valid():
		if what == "entity":
			var fn := hit as Callable
			if fn.get_argument_count() >= 4:
				fn.call(source, car, race, owner_of(race, source))
			else:
				fn.call(source, car, race)
		else:
			(hit as Callable).call(source, owner, car, race)
	var about := {"source": what, "source_kind": source["kind"], "source_id": source["id"]}
	if owner != null:
		about["owner"] = 1 if owner.is_opponent else 0
	elif int(source.get("owner", -1)) >= 0:
		about["owner"] = int(source["owner"])
	event("contact", car, about)
	var amount := int(source["damage"])
	if amount != 0:
		car.damage += amount
		about.erase("owner")
		about["amount"] = amount
		about["total"] = car.damage
		event("damage", car, about)


## The two points are within `reach` (polarRadius3D in 16 bit words, as the cars' own checks).
static func _near(a: Vector3i, b: Vector3i, reach: int) -> bool:
	var d := Vector3i(_s16(a.x - b.x), _s16(a.y - b.y), _s16(a.z - b.z))
	if absi(d.x) > reach or absi(d.y) > reach or absi(d.z) > reach:
		return false
	return BtoVm.polar_radius(BtoVm.polar_radius(d.x, d.y), d.z) <= reach


## `v` as a signed 16 bit word.
static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v
