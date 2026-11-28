extends RefCounted
## What race code, _race_input, and the opponent driver read of the race. No
## clock, controller, or node. SimApi adds the calls that change the race.

const SimCar := preload("sim_car.gd")

var _plugin_id: String
var _router: InputRouter
## Weak, as the race holds its SimPlugins, which hold this object.
var _race_ref: WeakRef
## _race_input's plugin bits, which the race records only after the filter;
## null reads the race's own.
var _input_bits: Variant = null
## path()'s answer, made on the first call: the race's path does not change.
var _path: Array[Dictionary] = []


func _init(plugin_id: String, router: InputRouter, race: Race = null, input_bits: Variant = null) -> void:
	_plugin_id = plugin_id
	_router = router
	_race_ref = weakref(race)
	_input_bits = input_bits


## The race tick now.
func tick() -> int:
	var race := _race()
	return race.state.game_frame if race != null else 0


## The race's ticks per second.
func fps() -> int:
	var race := _race()
	return race.state.fps if race != null else 0


## True while a replay plays.
func replaying() -> bool:
	var race := _race()
	return race != null and race.state.replaying


## True while the results screen's View Replay plays. The race's
## statistics then stay as they were.
func evaluation_replay() -> bool:
	var race := _race()
	return race != null and race.state.eval_replay


## Car `car`, read-only, a new SimCar each call. Null when there is none.
func car_state(car: int) -> SimCar:
	var sim_car := _car(car)
	return SimCar.new(sim_car, _plugin_id) if sim_car != null else null


## The track's path pieces, read-only copies of TrackMap.path, each with
## `kind`: its element's name in the original, such as "loop".
func path() -> Array[Dictionary]:
	var race := _race()
	if race == null or race.map == null:
		return [] as Array[Dictionary]
	if _path.is_read_only():
		return _path
	for piece: Dictionary in race.map.path:
		var copy := piece.duplicate(true)
		copy["kind"] = TrackObjects.TABLE[piece["element"]][0]
		copy.make_read_only()
		_path.append(copy)
	_path.make_read_only()
	return _path


## The computer driver's guide points through path piece `piece`. Empty off
## the path (no warning).
func guide_points(piece: int) -> Array[Vector3i]:
	var race := _race()
	if race == null or race.map == null or piece < 0 or piece >= race.map.path.size():
		return [] as Array[Vector3i]
	return race.map.guide_points(piece)


## The track element under `pos`: {kind (as path()'s), centre (Vector2i: its
## middle's x and z)}. Empty on open ground and off the map (no warning).
func element_at(pos: Vector3i) -> Dictionary:
	var race := _race()
	if race == null or race.map == null or pos.x < 0 or pos.z < 0:
		return {}
	var col := pos.x / TrackMap.TILE
	var row := pos.z / TrackMap.TILE
	if col >= TrackMap.SIZE or row >= TrackMap.SIZE:
		return {}
	var found := race.map.element_at(col, row)
	if found[0] == 0:
		return {}
	return {"kind": TrackObjects.TABLE[found[0]][0], "centre": Vector2i(found[1])}


## The entities on the track now, read-only.
func entities() -> Array[Dictionary]:
	var race := _race()
	var out: Array[Dictionary] = []
	if race == null:
		return out
	for e: Dictionary in race.state.entities:
		var copy := e.duplicate(true)
		copy.make_read_only()
		out.append(copy)
	return out


## The road surface under `pos`. A SimApi also runs pieces' point callables
## and _track_point. A SimView does not.
func surface_at(pos: Vector3i) -> Dictionary:
	var race := _race()
	return SimPlugins.surface_at(race, pos, _runs_track_code()) if race != null else {}


## The height of car `car`'s body above its wheels' contacts. 0 for no car.
func body_height(car: int) -> int:
	var sim_car := _car(car)
	return SimPlugins.body_height(sim_car) if sim_car != null else 0


## `offset` from car `car`'s middle, turned as the car stands.
## Vector3i.ZERO for no car. With Vector3i.ZERO, the car's place.
func mount_point(car: int, offset: Vector3i) -> Vector3i:
	var sim_car := _car(car)
	return SimPlugins.mount_point(sim_car, offset) if sim_car != null else Vector3i.ZERO


## Car `car`'s place for a later respawn: {position (as SimCar's), heading,
## in 1/1024 turns, path (keep as is)}. Empty for no car.
func respawn_point(car: int) -> Dictionary:
	var sim_car := _car(car)
	return sim_car.respawn_point() if sim_car != null else {}


## True when the plugin's action `action_id` was held in this tick. False for
## an action that the plugin did not add or that records no bit.
func held(action_id: String) -> bool:
	if _router == null or _failed():
		return false
	var action: Dictionary = _router.actions.get(action_id, {})
	if str(action.get("owner", "")) != _plugin_id:
		return _refuse("held", "action %s is not this plugin's" % action_id)
	var bit := _router.plugin_bit(action_id)
	if bit < 0:
		return _refuse("held", "action %s records no bit" % action_id)
	return _bits() & (1 << bit) != 0


## The plugin's tick value `value_id` in this tick. 0 when it has none.
func tick_value(value_id: String) -> int:
	if _router == null or _failed():
		return 0
	if _router.tick_value_owner(value_id) != _plugin_id:
		_refuse("tick_value", "tick value %s is not this plugin's" % value_id)
		return 0
	return _router.tick_value(value_id, _router.tick_value_width(value_id), _bits())


func _race() -> Race:
	return _race_ref.get_ref() as Race


## Car number `car` of the race, null for none.
func _car(car: int) -> CarSim:
	var race := _race()
	if race == null or car < 0 or car >= race.cars.size():
		return null
	return race.cars[car]


func _bits() -> int:
	if _input_bits != null:
		return _input_bits
	var race := _race()
	return race.state.plugin_bits if race != null else 0


func _runs_track_code() -> bool:
	return false


## A failed plugin's actions and tick values read as unheld and 0.
func _failed() -> bool:
	var host := _router.host
	var info := host.info_of(_plugin_id) if host != null else null
	return info != null and not info.failed.is_empty()


## Logs "[<id>] sim.<call>: <why>" and returns false.
func _refuse(call_name: String, why: String) -> bool:
	push_warning("%ssim.%s: %s" % [PluginHost.tag(_plugin_id), call_name, why])
	return false
