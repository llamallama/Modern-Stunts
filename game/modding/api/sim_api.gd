extends "sim_view.gd"
## What race code gets: SimView's reads and the calls that change the race,
## each deterministic, so replays play the same.


## The plugin's own values on car `car`, kept through rewinds.
func data_of(car: int) -> Dictionary:
	var sim_car := _car(car)
	return sim_car.data_of(_plugin_id) if sim_car != null else {}


## A new entity of `kind_id` at `pos`, valid this tick. Empty for an unknown
## kind.
func spawn(kind_id: String, pos: Vector3i, vel := Vector3i.ZERO, extra := {}, owner_car := -1) -> Dictionary:
	var race := _race()
	if race == null or race.plugins == null:
		return {}
	if not race.plugins.entity_kinds.has(kind_id):
		_refuse("spawn", "no entity kind %s" % kind_id)
		return {}
	return race.plugins.spawn(race, kind_id, pos, vel, extra, _car(owner_car))


## Takes entity `entity_id` off the track. False when it is gone (no warning).
func despawn(entity_id: int) -> bool:
	var race := _race()
	return race != null and race.plugins != null and race.plugins.remove_entity(race, entity_id)


## A new attachment of `kind_id` on car `car` until the race resets or
## detach. Empty for an unknown kind.
func attach(car: int, kind_id: String, extra := {}) -> Dictionary:
	var sim_car := _car(car)
	if sim_car == null or sim_car.plugins == null:
		return {}
	if not sim_car.plugins.attachment_kinds.has(kind_id):
		_refuse("attach", "no attachment kind %s" % kind_id)
		return {}
	return sim_car.plugins.attach(sim_car, kind_id, extra)


## Takes attachment `attachment_id` off its car. False when it is gone (no
## warning).
func detach(attachment_id: int) -> bool:
	var race := _race()
	if race == null or race.plugins == null:
		return false
	for sim_car in race.cars:
		if race.plugins.detach(sim_car, attachment_id):
			return true
	return false


## Car `car` back at rest at `point`, its crash undone. False once it has
## finished or the race is over (no warning).
func respawn(car: int, point: Dictionary) -> bool:
	var sim_car := _car(car)
	return sim_car != null and _race().respawn(sim_car, point)


## Car `car`'s grip times `scale` / 256 for `ticks` racing ticks, or lasting
## for 0. False for no car.
func set_grip(car: int, scale: int, ticks := 0) -> bool:
	var sim_car := _car(car)
	if sim_car != null:
		sim_car.set_grip(scale, ticks)
	return sim_car != null


## Car `car`'s engine power times `scale` / 256, timed as set_grip.
func set_power(car: int, scale: int, ticks := 0) -> bool:
	var sim_car := _car(car)
	if sim_car != null:
		sim_car.set_power(scale, ticks)
	return sim_car != null


## Car `car`'s brakes times `scale` / 256, timed as set_grip.
func set_brakes(car: int, scale: int, ticks := 0) -> bool:
	var sim_car := _car(car)
	if sim_car != null:
		sim_car.set_brakes(scale, ticks)
	return sim_car != null


## Car `car` travels against its heading while `on`, until a reset or respawn.
## False for no car (no warning) or the computer driver, which steers by its nose.
func set_backwards(car: int, on: bool) -> bool:
	var sim_car := _car(car)
	if sim_car == null:
		return false
	if on and sim_car.is_opponent and not sim_car.human:
		_refuse("set_backwards", "the computer driver steers by its nose")
		return false
	sim_car.backwards = on
	return true


## Car `car` shifts into `gear` as its gearbox does: the knob moves, then the
## gear holds. False for no car (no warning) or a gear past its top.
func shift_gear(car: int, gear: int) -> bool:
	var sim_car := _car(car)
	if sim_car == null:
		return false
	if gear < 0 or gear > sim_car.car.num_gears:
		_refuse("shift_gear", "car %d has no gear %d" % [car, gear])
		return false
	sim_car.shift_to(gear)
	return true


## Car `car`'s gearbox automatic or manual, until the race resets. False
## outside sim_reset.
func set_automatic(car: int, on: bool) -> bool:
	if not _in_reset("set_automatic"):
		return false
	var sim_car := _car(car)
	if sim_car == null or sim_car.plugins == null:
		return false
	sim_car.plugins.keep_until_reset(sim_car, &"automatic")
	sim_car.automatic = on
	return true


## Car `car` waits after a crash for a respawn, holding the race's end,
## until the race resets. False outside sim_reset.
func set_respawns(car: int, on: bool) -> bool:
	if not _in_reset("set_respawns"):
		return false
	var sim_car := _car(car)
	if sim_car == null or sim_car.plugins == null:
		return false
	sim_car.plugins.keep_until_reset(sim_car, &"respawns")
	sim_car.respawns = on
	return true


func _runs_track_code() -> bool:
	return true


## True in a sim_reset hook; else false, with a warning, since a rewind does
## not restore what these calls set.
func _in_reset(call_name: String) -> bool:
	var race := _race()
	if race != null and race.plugins != null and race.plugins.resetting:
		return true
	return _refuse(call_name, "called outside sim_reset")
