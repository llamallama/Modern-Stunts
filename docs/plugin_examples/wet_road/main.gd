extends StuntsPlugin
## An example of the sim's per-car values, queries and race options (not in any search path):
##   race options   plugin.cfg's grip and spray change the race (a sim plugin's options do unless
##                  "race": false), so get_option gives a replay's recorded values while it plays and
##                  the race reads them only at sim_reset; look ("race": false) is a view setting
##   CarSim.set_grip  every car's grip at the Grip % from the race's start (ticks 0: lasting, kept by
##                  the state copies); a puddle's touch halves it for half a second (ticks: then back
##                  to the lasting value)
##   surface_at / on_road  each car on the ground leaves a puddle on the road behind it every two
##                  seconds (on its level, not on water or grass), at most MAX in all, the oldest dried
##   owner, ignore_owner  a puddle knows the car whose spray left it and that car drives through it
##                  (ignore_owner -1); the hit callable's fourth argument is that car
##   update, frame  the puddle's node fades over its last two seconds (view only)
## Deterministic: integers, no clock. No flags or env vars.

const KIND := "wet_road_example.puddle"
const MAX := 8
## The puddle's reach (radius, world units) and life (seconds); behind the car's rear (car-local).
const RADIUS := 24
const LIFE := 10
const BEHIND := Vector3i(0, 0, -140)


## Race state (register_sim_state): the grip for this race, the spray, the next puddle's tick.
class RaceVars:
	extends RefCounted
	var grip := 256
	var spray := true
	var next_puddle := 0


var vars := RaceVars.new()
## Not race state: touches seen (a headless check reads it).
var touches := 0


func _plugin_loaded() -> void:
	add_entity_kind(KIND, {"radius": RADIUS, "ttl": 20 * LIFE, "ignore_owner": -1, "hit": _puddle_hit, "node": _puddle_node, "update": _puddle_update})
	register_sim_state(vars)


## The race's start: the recorded (or set) grip on every car, no puddles.
func _sim_reset(race: Race) -> void:
	@warning_ignore("integer_division")
	vars.grip = int(get_option("grip")) * 256 / 100
	vars.spray = bool(get_option("spray"))
	vars.next_puddle = race.state.fps * 2
	for car in race.cars:
		car.set_grip(vars.grip)
	var ids := []
	for e: Dictionary in race.state.entities:
		if e["kind"] == KIND:
			ids.append(e["id"])
	for id: int in ids:
		race.plugins.remove_entity(race, id)


## Every two seconds each car on the ground, not crashed, leaves a puddle behind it.
func _sim_tick_end(race: Race) -> void:
	if not vars.spray or race.state.game_frame < vars.next_puddle:
		return
	vars.next_puddle = race.state.game_frame + race.state.fps * 2
	for car in race.cars:
		if car.crash_state != 0 or not car.on_ground or car.speed2 < 0x400:
			continue
		var at := SimPlugins.mount_point(car, {"mount": BEHIND})
		var road := SimPlugins.surface_at(race, at)
		if int(road["surface"]) in [TrackMap.WATER, TrackMap.GRASS]:
			continue
		_dry_oldest(race)
		race.plugins.spawn(race, KIND, SimPlugins.on_road(race, at), Vector3i.ZERO, {"ttl": race.state.fps * LIFE}, car)


func _dry_oldest(race: Race) -> void:
	var mine := race.state.entities.filter(func(e: Dictionary) -> bool: return e["kind"] == KIND)
	if mine.size() >= MAX:
		race.plugins.remove_entity(race, int(mine[0]["id"]))


## A car in a puddle: half the wet grip for half a second (then back to the wet grip); a car in
## its own puddle (only once its ignore_owner has run out: never with -1, but a spawn may give a
## count) a quarter less.
func _puddle_hit(_puddle: Dictionary, car: CarSim, race: Race, owner: CarSim) -> void:
	touches += 1
	@warning_ignore("integer_division")
	var scale := vars.grip * 3 / 4 if owner == car else vars.grip / 2
	@warning_ignore("integer_division")
	car.set_grip(scale, race.state.fps / 2)


func _puddle_node(_puddle: Dictionary) -> Node3D:
	var disc := CylinderMesh.new()
	disc.top_radius = RADIUS / 40.0
	disc.bottom_radius = disc.top_radius
	disc.height = 0.01
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.1, 0.12, 0.16) if str(get_option("look")) == "Dark" else Color(0.55, 0.62, 0.7)
	material.roughness = 0.05
	var mesh := MeshInstance3D.new()
	mesh.mesh = disc
	mesh.material_override = material
	mesh.position.y = 0.02
	var root := Node3D.new()
	root.add_child(mesh)
	return root


## Each picture: fade over the last two seconds (its ttl between ticks).
func _puddle_update(puddle: Dictionary, node: Node3D, frame: Dictionary) -> void:
	var left := float(puddle["ttl"]) - float(frame["alpha"])
	var share := clampf(left / float(int(frame["fps"]) * 2), 0.0, 1.0)
	(node.get_child(0) as GeometryInstance3D).transparency = 1.0 - share
