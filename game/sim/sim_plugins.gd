class_name SimPlugins
extends RefCounted
## A race's plugin side (docs/plugins/simulation.md), null when no plugin
## touches the sim. Taken as the race is made; it holds no race.

const SimView := preload("res://modding/api/sim_view.gd")
const SimApi := preload("res://modding/api/sim_api.gd")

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

## The hooks whose callables are taken when the race is made; all but
## sim_event are race code and get the plugin's SimApi first.
const SIM_HOOKS := ["sim_reset", "sim_before_player", "sim_after_opponent", "sim_after_camera", "sim_tick_end", "track_point", "sim_event"]

var registry: SimRegistry
var host: PluginHost
## This tick's events (cleared as the tick starts).
var events: Array = []
## Hooks joined when the race was made; the others are never called.
var track_point_on := false
var _events_on := false
## Change trackers for events: per car (player first) the guide's penalty and
## piece after the last tick, and the opponent near flag.
var _last_penalty := PackedInt32Array([0, 0])
var _last_piece := PackedInt32Array([0, 0])
var _last_near := 0
## Plugin state objects the state copies keep.
var state_objects: Array = []
## SIM_HOOKS' [Callable, owner id] entries as the race was made.
var _hook_entries := {}
## Bumped by resync: entity ids may repeat after one (entity_serial goes back),
## so PluginViews rebuilds its nodes.
var generation := 0
## SimRegistry.drive_opponent's callable, invalid without, and its SimView.
var _opponent_driver := Callable()
var _driver_view: SimView
## The registry's entity and attachment kinds as the race was made.
var entity_kinds := {}
var attachment_kinds := {}
## Plugin id -> its SimApi for this race; they hold the race weakly.
var _sims := {}
var _race_ref := WeakRef.new()
## [car number, member] -> the value before a sim call set it, given back
## at a reset.
var _kept := {}
## True while the sim_reset hooks run.
var resetting := false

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
## drive_opponent's options: its input starts a waiting race; its car is heard
## from the player's position; its car and the player's trade start places.
var opponent_starts_race := false
var opponent_heard_as_player := false
var opponent_starts_swapped := false


func _init(sim_registry: SimRegistry) -> void:
	registry = sim_registry
	host = registry.host
	entity_kinds = registry.entity_kinds.duplicate()
	attachment_kinds = registry.attachment_kinds.duplicate()
	for routine_name in SimRegistry.routine_names():
		set(routine_name, registry.resolve(routine_name, _sim_of))
	for entry: Array in registry.states:
		state_objects.append(entry[0])
	if registry.drives_opponent():
		_opponent_driver = registry.opponent_driver["fn"]
		_driver_view = SimView.new(str(registry.opponent_driver["owner"]), _router())
		var entry := registry.opponent_entry()
		opponent_starts_race = bool(entry["starts_race"])
		opponent_heard_as_player = bool(entry["heard_as_player"])
		opponent_starts_swapped = bool(entry["starts_swapped"])
	for hook_name: String in SIM_HOOKS:
		_hook_entries[hook_name] = host.hook_entries(hook_name) if host != null else []
	track_point_on = not _hook_entries["track_point"].is_empty()
	_events_on = not _hook_entries["sim_event"].is_empty()


## Race.set_plugins: the race's objects point here.
func attach_to(race: Race) -> void:
	_race_ref = weakref(race)
	for sim: SimApi in _sims.values():
		sim._race_ref = _race_ref
	if _driver_view != null:
		_driver_view._race_ref = _race_ref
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


## The second player's input byte this tick, 0 when its callable gives none.
func opponent_input() -> int:
	var out: Variant = _opponent_driver.call(_driver_view) if _opponent_driver.is_valid() else 0
	return int(out) & 0xFF if out is int else 0


## Plugin `plugin_id`'s SimApi for this race, made on first ask.
func _sim_of(plugin_id: String) -> SimApi:
	if not _sims.has(plugin_id):
		_sims[plugin_id] = SimApi.new(plugin_id, _router(), _race_ref.get_ref())
	return _sims[plugin_id]


func _router() -> InputRouter:
	return host.game.input if host != null and host.game != null else null


## A sim call is about to set `car`'s `member`: it comes back at the reset.
func keep_until_reset(car: CarSim, member: StringName) -> void:
	var key := [car.number, member]
	if not _kept.has(key):
		_kept[key] = car.get(member)


# --- stages (Race.step) ---

func begin_tick() -> void:
	events.clear()


func before_player() -> void:
	_call("sim_before_player", [])


func after_opponent(race: Race) -> void:
	if race.state.opponent_near != _last_near:
		_last_near = race.state.opponent_near
		event("opponent_near", null, {"shown": _last_near != 0, "side": _last_near}, race.state.game_frame)
	_call("sim_after_opponent", [])


func after_camera() -> void:
	_call("sim_after_camera", [])


func tick_end(race: Race) -> void:
	for car in race.cars:
		car.count_scales()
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
	_call("sim_tick_end", [])
	flush()


## This tick's events to the sim_event hook, start sequence ticks included.
func flush() -> void:
	if not _events_on:
		return
	for e: Dictionary in events:
		for entry: Array in _hook_entries["sim_event"]:
			var fn: Callable = entry[0]
			if fn.is_valid():
				PluginHost.call_as(entry[1], fn, [e])


## init_game_state: resync the change trackers, then sim_reset.
func reset(race: Race) -> void:
	events.clear()
	resync(race)
	for key: Array in _kept:
		race.cars[key[0]].set(key[1], _kept[key])
	_kept.clear()
	resetting = true
	_call("sim_reset", [])
	resetting = false


## Calls the race's entries of race hook `hook_name` with their plugin's
## SimApi first, each with PluginHost.acting set to its plugin.
func _call(hook_name: String, args: Array) -> void:
	for entry: Array in _hook_entries[hook_name]:
		var fn: Callable = entry[0]
		if fn.is_valid():
			PluginHost.call_as(entry[1], fn, [_sim_of(entry[1])] + args)


## Change trackers from the race as it is, so a restore makes no events.
func resync(race: Race) -> void:
	generation += 1
	_last_near = race.state.opponent_near
	for i in mini(race.cars.size(), 2):
		_last_penalty[i] = race.cars[i].guide.penalty
		_last_piece[i] = race.cars[i].guide.piece_now


## TrackMap.probe3's result through the track_point hook, after the sim.
func track_point(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i) -> void:
	_call("track_point", [hit, pos, prev])


## A sim event (EVENTS) for `car`; with a null car `tick` gives the tick.
func event(kind: String, car: CarSim, data := {}, tick := -1) -> void:
	var e := data.duplicate()
	e["kind"] = kind
	e["car"] = _car_index(car)
	e["tick"] = car.state.game_frame if car != null else tick
	e.make_read_only()
	events.append(e)


# --- entities and attachments ---

## A new entity; `extra` overrides its kind's defaults. The returned Dictionary
## is valid this tick only: restores make new ones.
func spawn(race: Race, kind: String, pos: Vector3i, vel := Vector3i.ZERO, extra := {}, owner: CarSim = null) -> Dictionary:
	var spec: Dictionary = entity_kinds.get(kind, {})
	if spec.is_empty():
		return {}
	race.state.entity_serial += 1
	var e := {"id": race.state.entity_serial, "kind": kind, "pos": pos, "vel": vel,
		"radius": int(spec.get("radius", 0)), "damage": int(spec.get("damage", 0)), "ttl": int(spec.get("ttl", 0)),
		"once": bool(spec.get("once", false)), "owner": _car_index(owner), "ignore_owner": int(spec.get("ignore_owner", 0)), "data": {}}
	e.merge(extra, true)
	race.state.entities.append(e)
	return e


static func _car_index(car: CarSim) -> int:
	return -1 if car == null else (1 if car.is_opponent else 0)


## The road under `pos`, whose y picks the deck on a bridge. `hooks` false (from
## the view) skips track_point and the pieces' point callables.
static func surface_at(race: Race, pos: Vector3i, hooks := true) -> Dictionary:
	var map := race.map
	if map == null:
		return {"surface": TrackMap.ROAD, "height": 0, "above": pos.y, "plane": 0, "wall": TrackMap.NO_WALL}
	var hit := map.probe3(pos, pos, hooks)
	return {"surface": hit.surface, "height": floori(map.ground_height(hit, pos.x, pos.z)),
		"above": map.height_above(hit, pos.x, pos.y, pos.z), "plane": hit.plane, "wall": hit.wall}


## Height of the body (car_posWorld1 >> 6, as _pos64) above the wheels' mean
## contact height.
static func body_height(car: CarSim) -> int:
	var w := car.wheels
	var sum := w.whl1[0].y + w.whl1[1].y + w.whl1[2].y + w.whl1[3].y
	return (floori(w.body.y) >> 6) - floori(sum / 4.0)


## False when entity `id` is gone.
func remove_entity(race: Race, id: int) -> bool:
	var list := race.state.entities
	for i in list.size():
		if int(list[i]["id"]) == id:
			list.remove_at(i)
			return true
	return false


## A new attachment of `kind` on `car`; `extra` overrides its kind's defaults.
func attach(car: CarSim, kind: String, extra := {}) -> Dictionary:
	var spec: Dictionary = attachment_kinds.get(kind, {})
	if spec.is_empty():
		return {}
	car.state.entity_serial += 1
	var a := {"id": car.state.entity_serial, "kind": kind, "mount": spec.get("mount", Vector3i.ZERO) as Vector3i,
		"radius": int(spec.get("radius", 0)), "damage": int(spec.get("damage", 0)), "once": bool(spec.get("once", false)), "data": {}}
	a.merge(extra, true)
	car.attachments.append(a)
	return a


## False when `car` has no attachment `id`.
func detach(car: CarSim, id: int) -> bool:
	for i in car.attachments.size():
		if int(car.attachments[i]["id"]) == id:
			car.attachments.remove_at(i)
			return true
	return false


## `offset` (car-local world units) from the car's middle, as it stands now.
static func mount_point(car: CarSim, offset: Vector3i) -> Vector3i:
	var m := Mat14.rot_zxy(-car.wheels.rot_z, -car.wheels.rot_x, car.heading_units, 0)
	return Mat14.mul_vector(offset, m) + car._pos64()


## Steps each entity present at the start once: tick, move, contacts, ttl. New
## ones wait a tick; removed ones are skipped.
func _step_entities(race: Race) -> void:
	var list := race.state.entities
	if list.is_empty():
		return
	for e: Dictionary in list.duplicate():
		if _index_of(list, e) < 0:
			continue
		var spec: Dictionary = entity_kinds.get(e["kind"], {})
		var tick: Variant = spec.get("tick")
		if tick is Callable and (tick as Callable).is_valid():
			(tick as Callable).call(_sim_of(spec["owner"]), e)
		if _index_of(list, e) < 0:
			continue  # its tick removed it
		e["pos"] = (e["pos"] as Vector3i) + (e["vel"] as Vector3i)
		var gone := false
		var passes := int(e.get("owner", -1)) if int(e.get("ignore_owner", 0)) != 0 else -1
		if int(e["radius"]) > 0:
			for car in race.cars:
				if passes >= 0 and _car_index(car) == passes:
					continue
				if _near(e["pos"], car._pos64(), int(e["radius"]) + int(car.car.collide_box.w)):
					_contact(e, "entity", spec, car, int(e.get("owner", -1)))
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


## Steps each car's attachments as _step_entities does.
func _step_attachments(race: Race) -> void:
	for car in race.cars:
		var list := car.attachments
		for a: Dictionary in list.duplicate():
			if _index_of(list, a) < 0:
				continue
			var spec: Dictionary = attachment_kinds.get(a["kind"], {})
			var tick: Variant = spec.get("tick")
			if tick is Callable and (tick as Callable).is_valid():
				(tick as Callable).call(_sim_of(spec["owner"]), a, car.number)
			if _index_of(list, a) < 0:
				continue
			var gone := false
			if int(a["radius"]) > 0:
				var at := mount_point(car, a["mount"] as Vector3i)
				for other in race.cars:
					if other != car and _near(at, other._pos64(), int(a["radius"]) + int(other.car.collide_box.w)):
						_contact(a, "attachment", spec, other, car.number)
						if bool(a["once"]):
							gone = true
							break
			if gone:
				var i := _index_of(list, a)
				if i >= 0:
					list.remove_at(i)


## Index of this very Dictionary in `list` (by identity), -1 if absent.
static func _index_of(list: Array, thing: Dictionary) -> int:
	for i in list.size():
		if is_same(list[i], thing):
			return i
	return -1


## `car` touched `source`, which belongs to car `owner_car` (-1 none).
func _contact(source: Dictionary, what: String, spec: Dictionary, car: CarSim, owner_car: int) -> void:
	var hit: Variant = spec.get("hit")
	if hit is Callable and (hit as Callable).is_valid():
		(hit as Callable).call(_sim_of(spec["owner"]), source, car.number, owner_car)
	var about := {"source": what, "source_kind": source["kind"], "source_id": source["id"]}
	if owner_car >= 0:
		about["owner"] = owner_car
	event("contact", car, about)
	var amount := int(source["damage"])
	if amount != 0:
		car.damage += amount
		about.erase("owner")
		about["amount"] = amount
		about["total"] = car.damage
		event("damage", car, about)


## polarRadius3D in 16 bit words, as the cars' own checks.
static func _near(a: Vector3i, b: Vector3i, reach: int) -> bool:
	var d := Vector3i(CarSim._s16(a.x - b.x), CarSim._s16(a.y - b.y), CarSim._s16(a.z - b.z))
	return CarSim.within_reach(d, reach)
