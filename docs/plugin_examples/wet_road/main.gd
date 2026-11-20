extends StuntsPlugin
## Example of per-car grip, road queries, entity owners and race options (grip,
## spray; look is view-only). Deterministic: integers, no clock.

const KIND := "wet_road_example.puddle"
const MAX := 8
## Puddle radius (world units), life (s), spawn point behind the car (local).
const RADIUS := 24
const LIFE := 10
const BEHIND := Vector3i(0, 0, -140)


## Race state (register_sim_state).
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


## Race options are read only here; a replay's recorded values while it plays.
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


## Every 2 s each moving car on the ground leaves a puddle behind it, on its own
## level, never on water or grass; at most MAX, the oldest dried.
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


## Half the race's grip for half a second; a quarter less in its own puddle
## (once ignore_owner runs out: never with -1, but a spawn may give a count).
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


## View only: the node fades over its last two seconds (ttl between ticks).
func _puddle_update(puddle: Dictionary, node: Node3D, frame: Dictionary) -> void:
	var left := float(puddle["ttl"]) - float(frame["alpha"])
	var share := clampf(left / float(int(frame["fps"]) * 2), 0.0, 1.0)
	(node.get_child(0) as GeometryInstance3D).transparency = 1.0 - share
