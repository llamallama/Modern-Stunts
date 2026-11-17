extends StuntsPlugin
## Oil Slicks: a recorded "Oil slick" action (O, a controller's left face button) that pours oil
## behind the player's car while held, one slick every half second, six a race. A car (the player's
## or the opponent's) that drives over a slick loses its grip for a second: its steering does nothing
## and it slides sideways, a little slower each tick. The slicks lie on the road where they were
## poured and dry up after twelve seconds of race time.
## How: the slicks are sim entities (add_entity_kind: RaceState.entities, with a ttl and a hit
## callable), so the state copies keep them: a rewind, a replay jump and Restart put back the slicks
## there were at that tick. The skid is per car (CarSim.data_of, kept the same way); the tank and the
## next drop's tick are RaceVars (register_sim_state). The drops come from the tick's recorded plugin
## bits (race.state.plugin_bits, never the keys), so a replay pours the same oil. Routines wrapped:
## upd_statef20_from_steer_input (no steering while skidding) and update_grip (the slide). Integer
## arithmetic, no clock: deterministic. Drawn by the kind's node callable (PluginViews places it).
## No flags or env vars.

const ACTION := "oil_slicks.pour"
const KIND := "oil_slicks.slick"
## Slicks per race, half a second between two, twelve seconds on the road, a second of skid.
const TANK := 6
## Where a slick lands: behind the car's rear, down on the road (car-local world units).
const MOUNT := Vector3i(0, -8, -150)
## A slick's reach: its radius plus the car's own (SimPlugins' contact).
const RADIUS := 30
## The slide's turn of car_36MwhlAngle each skidding tick, and the speed it loses (speed2 >> LOSS).
const SLIDE := 0x0C
const LOSS := 7


## Race state (register_sim_state): put back by rewinds, replay jumps and Restart.
class RaceVars:
	extends RefCounted
	var tank := TANK
	var next_drop := 0
	var poured := 0


var vars := RaceVars.new()
var _bit := -1
## Not race state: contacts and drops seen (for a check, or a HUD).
var hits := 0


func _plugin_loaded() -> void:
	if game == null or game.input == null:
		fail("no input router: the Oil slick action cannot be added")
		return
	game.input.add_action(ACTION, {"label": "Oil slick", "keys": ["O"], "pad": ["face_left"]})
	_bit = game.input.plugin_bit(ACTION)
	add_entity_kind(KIND, {"radius": RADIUS, "damage": 0, "ttl": 20 * 12, "tick": Callable(), "hit": _slick_hit, "node": _slick_node})
	wrap_routine("upd_statef20_from_steer_input", _steer)
	wrap_routine("update_grip", _grip)
	register_sim_state(vars)


## The race at its start: a full tank, the road clean (Restart and a replay from tick 0 too).
func _sim_reset(race: Race) -> void:
	vars.tank = TANK
	vars.next_drop = 0
	vars.poured = 0
	var ids := []
	for e: Dictionary in race.state.entities:
		if e["kind"] == KIND:
			ids.append(e["id"])
	for id: int in ids:
		race.plugins.remove_entity(race, id)


## Held this tick (the recorded bit): a slick behind the player's car, when the tank and the wait allow.
func _sim_before_player(race: Race) -> void:
	var held := _bit >= 0 and race.state.plugin_bits & (1 << _bit) != 0
	var car := race.player
	var tick := race.state.game_frame
	if not held or vars.tank <= 0 or tick < vars.next_drop or car.crash_state != 0:
		return
	var fps := race.state.fps
	var at := SimPlugins.mount_point(car, {"mount": MOUNT})
	@warning_ignore("integer_division")
	race.plugins.spawn(race, KIND, at, Vector3i.ZERO, {"ttl": fps * 12, "data": {"by": 0, "armed": tick + fps / 2}})
	vars.tank -= 1
	vars.poured += 1
	@warning_ignore("integer_division")
	vars.next_drop = tick + fps / 2


## A car over a slick: a second of skid, the slide's side set when it starts (the slick's id).
func _slick_hit(slick: Dictionary, car: CarSim, race: Race) -> void:
	var data: Dictionary = slick.get("data", {})
	if car == race.player and int(data.get("by", -1)) == 0 and race.state.game_frame < int(data.get("armed", 0)):
		return  # still dripping off the car that poured it
	var mine := car.data_of(info.id)
	if int(mine.get("skid", 0)) <= 0:
		mine["side"] = 1 if int(slick["id"]) % 2 == 0 else -1
		hits += 1
	mine["skid"] = race.state.fps


func _skidding(car: CarSim) -> bool:
	return int(car.data_of(info.id).get("skid", 0)) > 0


## No grip, no steering: the wheel goes back to the centre while the car skids.
func _steer(car: CarSim, steer: int, original: Callable) -> void:
	original.call(car, 0 if _skidding(car) else steer)


## The original's grip, then the skid: the slide turned further each tick, a little speed lost.
func _grip(car: CarSim, original: Callable) -> void:
	original.call(car)
	var mine := car.data_of(info.id)
	var left := int(mine.get("skid", 0))
	if left <= 0:
		return
	mine["skid"] = left - 1
	var angle := car.wheel_angle36 + int(mine.get("side", 1)) * SLIDE
	car.wheel_angle36 = ((angle + 0x8000) & 0xFFFF) - 0x8000
	car.speed2 -= car.speed2 >> LOSS
	car.speed = car.speed2


## A slick on the road: a few dark, glossy puddles of slightly different sizes.
func _slick_node(slick: Dictionary) -> Node3D:
	var root := Node3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.04, 0.03, 0.05)
	material.metallic = 0.6
	material.roughness = 0.08
	var seed_id := int(slick["id"])
	for i in 3:
		var disc := CylinderMesh.new()
		var r := (0.22 + 0.06 * ((seed_id * 7 + i * 3) % 4)) * float(RADIUS) / 30.0
		disc.top_radius = r
		disc.bottom_radius = r
		disc.height = 0.01
		disc.radial_segments = 20
		var mesh := MeshInstance3D.new()
		mesh.mesh = disc
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.position = Vector3(0.12 * (i - 1), 0.02 + 0.002 * i, 0.08 * ((seed_id + i) % 3 - 1))
		root.add_child(mesh)
	return root
