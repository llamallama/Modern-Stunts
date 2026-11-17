extends StuntsPlugin
## Oil Slicks: a recorded "Oil slick" action (O, a controller's left face button) that pours oil
## behind the player's car while held, one slick every half second, six a race. A car (the player's
## or the opponent's) that drives over a slick loses most of its grip for a second: the original's
## slide takes over (it slides when it turns, slowing as a slide does, its tyres squealing), and the
## first touch turns its direction of travel a little off its body, as a knock from another car does.
## The slicks lie on the road where they were poured (on the level the car is on, a bridge's deck
## too), the car that poured one drives through it for half a second, and they shrink and fade away
## over their last two of twelve seconds of race time.
## How: the slicks are sim entities (add_entity_kind: RaceState.entities, with a ttl, an owner and
## ignore_owner, a hit callable), so the state copies keep them: a rewind, a replay jump and Restart
## put back the slicks there were at that tick. The skid is CarSim.set_grip (the grip scaled for a
## number of ticks, kept by the state copies), no routine wrapped; the slick goes down where
## SimPlugins.on_road puts it, not on water. The tank and the next drop's tick are RaceVars
## (register_sim_state). The drops come from the tick's recorded plugin bits (race.state.plugin_bits,
## never the keys), so a replay pours the same oil. Integer arithmetic, no clock: deterministic. Drawn
## by the kind's node callable (PluginViews places it) and faded by its update callable (view only).
## No flags or env vars.

const ACTION := "oil_slicks.pour"
const KIND := "oil_slicks.slick"
## Slicks per race.
const TANK := 6
## Where a slick lands: behind the car's rear (car-local world units), then down on the road.
const MOUNT := Vector3i(0, 0, -150)
## A slick's reach: its radius plus the car's own (SimPlugins' contact).
const RADIUS := 30
## The grip left on oil (CarSim.set_grip, 256 = all of it) and the first touch's turn of
## car_36MwhlAngle (1/1024 turns, the side by the slick's id).
const GRIP := 24
const KICK := 0x20


## Race state (register_sim_state): put back by rewinds, replay jumps and Restart.
class RaceVars:
	extends RefCounted
	var tank := TANK
	var next_drop := 0
	var poured := 0


var vars := RaceVars.new()
var _bit := -1
## Not race state: skids begun (for a check, or a HUD).
var hits := 0


func _plugin_loaded() -> void:
	if game == null or game.input == null:
		fail("no input router: the Oil slick action cannot be added")
		return
	game.input.add_action(ACTION, {"label": "Oil slick", "keys": ["O"], "pad": ["face_left"]})
	_bit = game.input.plugin_bit(ACTION)
	add_entity_kind(KIND, {"radius": RADIUS, "damage": 0, "ttl": 20 * 12, "hit": _slick_hit, "node": _slick_node, "update": _slick_update})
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


## Held this tick (the recorded bit): a slick on the road behind the player's car, when the tank and
## the wait allow (not on water: the drop waits).
func _sim_before_player(race: Race) -> void:
	var held := _bit >= 0 and race.state.plugin_bits & (1 << _bit) != 0
	var car := race.player
	var tick := race.state.game_frame
	if not held or vars.tank <= 0 or tick < vars.next_drop or car.crash_state != 0:
		return
	var behind := SimPlugins.mount_point(car, {"mount": MOUNT})
	if int(SimPlugins.surface_at(race, behind)["surface"]) == TrackMap.WATER:
		return
	var fps := race.state.fps
	@warning_ignore("integer_division")
	race.plugins.spawn(race, KIND, SimPlugins.on_road(race, behind), Vector3i.ZERO,
		{"ttl": fps * 12, "ignore_owner": fps / 2}, car)
	vars.tank -= 1
	vars.poured += 1
	@warning_ignore("integer_division")
	vars.next_drop = tick + fps / 2


## A car on a slick (each tick of the contact): its grip gone for a second from now; the first
## touch of a skid turns its travel off its body. Its owner passes through it while ignore_owner lasts.
func _slick_hit(slick: Dictionary, car: CarSim, race: Race, _owner: CarSim) -> void:
	if car.grip_ticks == 0:
		hits += 1
		var side := 1 if int(slick["id"]) % 2 == 0 else -1
		car.wheel_angle36 = CarSim._s16(car.wheel_angle36 + side * KICK)
	car.set_grip(GRIP, race.state.fps)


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


## Each picture: the slick shrinks and fades over its last two seconds (its ttl between ticks).
func _slick_update(slick: Dictionary, node: Node3D, frame: Dictionary) -> void:
	var fps := int(frame["fps"])
	var left := float(slick["ttl"]) - float(frame["alpha"])
	var share := clampf(left / float(fps * 2), 0.0, 1.0)
	node.scale = Vector3(0.3 + 0.7 * share, 1.0, 0.3 + 0.7 * share)
	for child in node.get_children():
		(child as GeometryInstance3D).transparency = 1.0 - share
