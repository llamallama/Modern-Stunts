extends StuntsPlugin
## An example sim plugin: every simulation hook of PluginHost.HOOKS and SimRegistry's registries once.
## No flags or env vars.
##   _plugin_loaded       two recorded actions (B boost, O oil: per-tick bits, kept in a replay's
##                        sidecar) and a cosmetic one (N, no bit); update_car_speed wrapped; the
##                        oil entity and spike attachment kinds; its RaceVars kept by the state copies
##   _car_data            FILTER: the player's car gets an eighth more grip (CarData.grip)
##   _track_point         ice (TrackMap.ICE) reads as dirt
##   _sim_reset           the spike on the player's front bumper, the boost tank full
##   _sim_before_player   O pressed this tick (race.state.plugin_bits, never the keys): a slick behind
##   _sim_after_opponent  the slicks counted in the player's CarSim.data_of
##   _sim_after_camera, _sim_tick_end  joined, nothing to do
##   _sim_event           counts each kind of event; logs the finish and the damage
## Deterministic: integers, the tick's recorded bits, no clock.

const BOOST := "sim_example.boost"
const OIL := "sim_example.oil"
const BEEP := "sim_example.beep"

## The race state of this plugin, kept by the race's state copies (register_sim_state): rewinds,
## replay jumps and Restart put its variables back.
class RaceVars:
	extends RefCounted
	var boost_left := 0
	var oil_was_down := false


var vars := RaceVars.new()
## Not race state: what the events said (the view side could show them).
var counts := {}
var _boost_bit := -1
var _oil_bit := -1


func _plugin_loaded() -> void:
	if game != null and game.input != null:
		game.input.add_action(BOOST, {"label": "Boost", "keys": ["B"]})
		game.input.add_action(OIL, {"label": "Oil slick", "keys": ["O"]})
		game.input.add_action(BEEP, {"label": "Beep", "keys": ["N"], "cosmetic": true})
		_boost_bit = game.input.plugin_bit(BOOST)
		_oil_bit = game.input.plugin_bit(OIL)
	wrap_routine("update_car_speed", _boosted_speed)
	add_entity_kind("sim_example.oil", {"radius": 24, "ttl": 20 * 30, "tick": Callable(), "hit": _oil_hit, "node": _oil_node})
	add_attachment_kind("sim_example.spike", {"mount": Vector3i(0, 8, 70), "radius": 12, "damage": 1, "node": _spike_node})
	register_sim_state(vars)


## The bits this plugin's actions have in a launch without game.input (a headless check sets them).
func set_bits(boost: int, oil: int) -> void:
	_boost_bit = boost
	_oil_bit = oil


func _car_data(data: CarData, _car_id: String, role: String) -> CarData:
	if role == "player":
		data.grip += data.grip >> 3
	return data


func _track_point(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i) -> void:
	if hit.surface == TrackMap.ICE:
		hit.surface = TrackMap.DIRT


func _sim_reset(race: Race) -> void:
	vars.boost_left = 20 * 5
	vars.oil_was_down = false
	race.plugins.attach(race.player, "sim_example.spike")


func _sim_before_player(race: Race) -> void:
	var oil := _oil_bit >= 0 and race.state.plugin_bits & (1 << _oil_bit) != 0
	if oil and not vars.oil_was_down:
		var car := race.player
		var behind := SimPlugins.mount_point(car, {"mount": Vector3i(0, 0, -80)})
		race.plugins.spawn(race, "sim_example.oil", behind)
	vars.oil_was_down = oil


## update_car_speed wrapped: the original, then while B is held (and the tank lasts) the player's
## car gains 0x40 (a quarter mph) a tick up to 0xF000.
func _boosted_speed(car: CarSim, input: int, original: Callable) -> void:
	original.call(car, input)
	if car.is_opponent or _boost_bit < 0 or car.state.plugin_bits & (1 << _boost_bit) == 0 or vars.boost_left <= 0:
		return
	vars.boost_left -= 1
	if car.speed2 < 0xF000:
		car.speed2 += 0x40
		car.speed = car.speed2


## The slicks on the track after the opponent's move: counted in the player's own data (CarSim.data_of,
## kept by the state copies).
func _sim_after_opponent(race: Race) -> void:
	race.player.data_of(info.id)["slicks"] = race.state.entities.size()


func _sim_after_camera(_race: Race) -> void:
	pass


func _sim_tick_end(_race: Race) -> void:
	pass


## A car over a slick: it slides (car_36MwhlAngle turned) and loses an eighth of its speed.
func _oil_hit(_slick: Dictionary, car: CarSim, _race: Race) -> void:
	car.wheel_angle36 = _s16(car.wheel_angle36 + 0x20)
	car.speed2 -= car.speed2 >> 3
	car.speed = car.speed2


func _sim_event(event: Dictionary) -> void:
	var kind := str(event["kind"])
	counts[kind] = int(counts.get(kind, 0)) + 1
	if kind == "finish":
		log_info("finished in %d ticks" % int(event["frame"]))
	elif kind == "damage":
		log_info("car %d damaged: %d" % [int(event["car"]), int(event["total"])])


func _oil_node(_slick: Dictionary) -> Node3D:
	var mesh := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.24
	disc.bottom_radius = 0.24
	disc.height = 0.01
	mesh.mesh = disc
	return mesh


func _spike_node(_spike: Dictionary) -> Node3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.04, 0.04, 0.2)
	mesh.mesh = box
	return mesh


## A word as a signed 16-bit number (the sim's angles wrap there).
static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v
