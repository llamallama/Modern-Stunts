extends StuntsPlugin
## Respawn plugin (sim): each driven car keeps a trail of points, one per path
## piece reached. The respawn action puts the car back at the last one and holds
## it still for PAUSE_SECONDS. With option crashes, a crashed car waits
## RESPAWN_SECONDS, then goes BACK_PIECES back once the other car is clear.

const ACTION := "respawner.use"
const P2_ACTION := "respawner.p2_use"
const RESPAWN_SECONDS := 3
## Pieces back a crashed car respawns. Each later respawn before a new piece
## goes one further back.
const BACK_PIECES := 3
## Seconds the respawn action holds the car still: long enough to cost time.
const PAUSE_SECONDS := 1.5
## Respawn points kept per car.
const TRAIL := 16
## World units the other car must be away from a respawn point.
const CLEAR := 300

var _bits := [-1, -1]


func _plugin_loaded() -> void:
	game.input.add_action(ACTION, {"label": "Respawn", "keys": ["Tab"], "pad": ["face_top"]})
	game.input.add_action(P2_ACTION, {"label": "Player 2: respawn", "keys": ["H"], "pad": ["face_top"], "mirrors": ACTION})
	_bits = [game.input.plugin_bit(ACTION), game.input.plugin_bit(P2_ACTION)]


## Each start: the driven cars wait after a crash with option crashes on, and
## their trails begin where they stand.
func _sim_reset(race: Race) -> void:
	for car in _cars(race):
		car.respawns = bool(get_option("crashes"))
		var own := car.data_of(info.id)
		own["trail"] = [car.respawn_point()]
		own["piece"] = car.path_piece()
		own["fresh"] = true
		own["held"] = false
		own["press"] = false
		own["pause_end"] = -1


## The respawn action (on its press), then the crash respawn.
func _sim_before_player(race: Race) -> void:
	for car in _cars(race):
		var own := car.data_of(info.id)
		var bit: int = _bits[1 if car.is_opponent else 0]
		var held := bit >= 0 and (race.state.plugin_bits >> bit) & 1 != 0
		var paused: bool = race.state.game_frame < int(own["pause_end"])
		if held and not own["held"] and car.crash_state != 3 and not paused:
			own["press"] = true
		own["held"] = held
		if own["press"]:
			if _respawn(race, car, 0 if own["fresh"] else 1):
				own["press"] = false
				var ticks := int(PAUSE_SECONDS * race.state.fps)
				car.set_power(0, ticks)
				own["pause_end"] = race.state.game_frame + ticks
			continue
		var waited := race.state.game_frame - car.crash_frame
		if race.waits_respawn(car) and waited >= RESPAWN_SECONDS * race.state.fps:
			_respawn(race, car, BACK_PIECES if own["fresh"] else 1)


## Adds a point to each car's trail when it reaches a new path piece, standing
## on that piece's tiles, on the ground and not sliding.
func _sim_tick_end(race: Race) -> void:
	for car in _cars(race):
		var own := car.data_of(info.id)
		var piece := car.path_piece()
		if piece < 0 or piece == own["piece"] or car.crash_state != 0 or not car.on_ground or car.sliding:
			continue
		var tiles: Rect2i = race.map.path[piece]["tiles"]
		if not tiles.has_point(_tile(car.position)):
			continue
		var trail: Array = own["trail"]
		trail.append(car.respawn_point())
		if trail.size() > TRAIL:
			trail.pop_front()
		own["piece"] = piece
		own["fresh"] = true


## Puts the car `back` points back along its trail once the other car is clear
## of that point. The trail then ends there.
func _respawn(race: Race, car: CarSim, back: int) -> bool:
	var own := car.data_of(info.id)
	var trail: Array = own["trail"]
	var i := maxi(trail.size() - 1 - back, 0)
	var at: Vector3 = trail[i]["position"]
	var other := race.opponent if car == race.player else race.player
	if other != null and other.crash_state == 0 and Vector2(other.position.x - at.x, other.position.z - at.z).length() < CLEAR:
		return false
	if not race.respawn(car, trail[i]):
		return false
	trail.resize(i + 1)
	own["piece"] = car.path_piece()
	own["fresh"] = false
	return true


## The cars a player drives: the player's, and the opponent's when a person
## drives it.
static func _cars(race: Race) -> Array[CarSim]:
	var cars: Array[CarSim] = [race.player]
	if race.opponent != null and race.opponent.human:
		cars.append(race.opponent)
	return cars


static func _tile(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x) >> 10, floori(at.z + CarSim.Z_OFFSET) >> 10)
