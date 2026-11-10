extends SceneTree
## Headless checks of the car simulation: engine, steering, surfaces, walls.


func _init() -> void:
	var dir := ProjectSettings.globalize_path("res://../reference/restunts/stunts/")
	var car := CarData.load_car(dir, "COUN")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	print("walls loaded: ", map.walls.size())

	# 1. Straight line on level, open ground: heading must not drift.
	var blank := Track.new()
	blank.items.resize(900)
	blank.terrain.resize(900)
	var sim := CarSim.new(car)
	sim.track_map = TrackMap.create(blank, pre.chunks["wall"], pre.chunks["plan"])
	sim.reset(Vector3(15000, 0, -15000), PI)
	for t in 400:
		sim.step(CarSim.INPUT_ACCELERATE)
	print("open ground, 20 s: mph=%.0f heading=%d" % [sim.mph(), sim.heading_units])

	# 2. Start of the default track: should be on road, then grass when leaving it.
	sim = CarSim.new(car)
	sim.track_map = map
	var start := _find_item(map, 1)
	var center := Vector3((start.x + 0.5) * 1024.0, 0, (start.y + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	sim.reset(center + Vector3(36, 0, 210), PI)
	for t in 60:
		sim.step(CarSim.INPUT_ACCELERATE)
	print("on the road: surfaces=%s mph=%.0f crash=%d" % [sim.surface_whl, sim.mph(), sim.crash_state])
	for t in 80:
		sim.step(CarSim.INPUT_ACCELERATE | CarSim.INPUT_STEER_RIGHT)
	print("steered right off the road: surfaces=%s mph=%.0f crash=%d pos=(%.0f, %.0f)" % [sim.surface_whl, sim.mph(), sim.crash_state, sim.position.x, sim.position.z + CarSim.Z_OFFSET])

	# 3. Drive at the barn from each side.
	var barn := _find_item(map, 0x9B)  # gas station (the barn stands on the hill)
	var bc := Vector2((barn.x + 0.5) * 1024.0, (barn.y + 0.5) * 1024.0)
	print("gas station tile ", barn, " center ", bc)
	for side in [[0, 1], [0, -1], [1, 0], [-1, 0]]:
		var dirv := Vector2(side[0], side[1])
		# start 700 units out, face the barn
		var p := bc + dirv * 700.0
		var heading := atan2(-dirv.x, -dirv.y)
		sim = CarSim.new(car)
		sim.track_map = map
		sim.reset(Vector3(p.x, 0, p.y - CarSim.Z_OFFSET), heading)
		var inside := false
		var min_dist := 1e9
		for t in 200:
			sim.step(CarSim.INPUT_ACCELERATE if sim.mph() < 25 else 0)
			var q := Vector2(sim.position.x, sim.position.z + CarSim.Z_OFFSET) - bc
			min_dist = minf(min_dist, maxf(absf(q.x), absf(q.y)))
			if absf(q.x) < 80.0 and absf(q.y) < 80.0:
				inside = true
		print("gas station from %s: closest %.0f (box half size 80 to 260), entered=%s, crash=%d, final mph=%.1f" % [side, min_dist, inside, sim.crash_state, sim.mph()])
		# fast
		sim.reset(Vector3(p.x, 0, p.y - CarSim.Z_OFFSET), heading)
		for t in 200:
			sim.step(CarSim.INPUT_ACCELERATE)
		print("   fast: crash=%d mph=%.1f" % [sim.crash_state, sim.mph()])
	# 4. Surfaces: the same left turn on road, dirt and ice (straight road tiles, test track).
	var t2 := Track.load_file("res://../tracks/all_items_1.trk")
	var map2 := TrackMap.create(t2, pre.chunks["wall"], pre.chunks["plan"])
	for paint in 3:
		var id := -1
		for i in TrackObjects.TABLE.size():
			var o: Array = TrackObjects.TABLE[i]
			if o[0] == "road" and o[1] == 0 and o[5] == 1 and o[3] == paint and o[4] == 0 and i < 64:
				id = i
				break
		var tile := _find_item(map2, id)
		var c2 := Vector2((tile.x + 0.5) * 1024.0, (tile.y + 0.5) * 1024.0)
		sim = CarSim.new(car)
		sim.track_map = map2
		sim.reset(Vector3(c2.x, 0, c2.y + 480.0 - CarSim.Z_OFFSET), PI)
		var line := "item 0x%02X paint %d: " % [id, paint]
		var first_surface := -1
		var max_slide := 0
		var turned := 0
		var h0 := sim.heading_units
		for t in 40:
			sim.step(CarSim.INPUT_ACCELERATE | (CarSim.INPUT_STEER_LEFT if t > 14 else 0))
			if first_surface < 0:
				first_surface = sim.surface_whl[0]
			if sim.sliding:
				max_slide += 1
		print(line, "surface=%d grip=%d ticks sliding=%d of 25 steering, mph=%.0f, steering=%d wheel=%d" % [first_surface, car.surface_grip[first_surface], max_slide, sim.mph(), sim.steering_angle, sim.front_wheel_angle])
	quit()


func _find_item(map: TrackMap, id: int) -> Vector2i:
	for row in 30:
		for col in 30:
			if map.item_at(col, row) == id:
				return Vector2i(col, row)
	return Vector2i(-1, -1)
