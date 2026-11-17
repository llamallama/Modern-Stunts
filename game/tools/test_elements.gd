extends SceneTree
## Drives every element along its axis in both directions at ~60 mph on an otherwise empty map
## and prints height range, tilt, crash state and how far the car got.
## IDS=64,65 limits the elements; SPEED=mph; STEER=BITS adds those input bits from tick S_FROM to S_TO;
## DETAIL=0 or 512 (the direction, as dir= prints it) prints every tick from FROM to TO with the wheels.


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var car := CarData.load_car(dir, "COUN")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var ids: Array = []
	if OS.get_environment("IDS") != "":
		for t in OS.get_environment("IDS").split(","):
			ids.append(int(t))
	else:
		for i in range(1, TrackObjects.TABLE.size()):
			var phys: int = TrackObjects.TABLE[i][5]
			if phys >= 10 and phys < 64:
				ids.append(i)
	var mph := float(OS.get_environment("SPEED")) if OS.get_environment("SPEED") != "" else 60.0
	for id in ids:
		var obj: Array = TrackObjects.TABLE[id]
		for flip in [0, 512]:
			var track := Track.new()
			track.items.resize(900)
			track.terrain.resize(900)
			var span: int = obj[4]
			# anchor on column 14, memory row 14 (+1 for the northern tile of tall elements)
			var arow := 14
			track.items[arow * 30 + 14] = id
			if span & 1:
				track.items[(arow - 1) * 30 + 14] = 0xFE
			if span & 2:
				track.items[arow * 30 + 15] = 0xFF
			if span == 3:
				track.items[(arow - 1) * 30 + 15] = 0xFD
			var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
			var found := map._element_at(14, arow)
			var center: Vector2 = found[1]
			var heading_units: int = (int(obj[1]) + flip) & 0x3FF
			var h := heading_units * TAU / 1024.0
			var fwd := Vector2(sin(h), cos(h))
			var perp := Vector2(fwd.y, -fwd.x)
			# Road lane at the entry edge: the middle of the paved run nearest the centre line.
			var runs: Array = []
			var run_start := -9999
			for lat in range(-500, 511, 10):
				var probe_at := center - fwd * 490.0 + perp * float(lat)
				var hit := map.probe(probe_at, probe_at, 0.0)
				var paved := hit.surface >= 1 and hit.surface <= 3 and lat <= 500
				if paved and run_start == -9999:
					run_start = lat
				elif not paved and run_start != -9999:
					runs.append(Vector2(run_start, lat - 10))
					run_start = -9999
			var lane := 0.0
			var best := 1e9
			for r in runs:
				var mid: float = (r.x + r.y) / 2.0
				if absf(mid) < best:
					best = absf(mid)
					lane = mid
			var start := center - fwd * 1800.0 + perp * lane
			var race := Race.new(map, car)
			var sim := race.player
			race.place(Vector3(start.x, 0, start.y - CarSim.Z_OFFSET), h)
			var min_y := 1e9
			var max_y := -1e9
			var max_pitch := 0.0
			var max_roll := 0.0
			var crash_tick := -1
			var kind := ""
			for t in 260:
				if sim.mph() < mph:
					sim.speed = int(mph * 256)
					sim.speed2 = sim.speed
				var steer := 0
				if OS.get_environment("STEER") != "" and t >= int(OS.get_environment("S_FROM")) and t < int(OS.get_environment("S_TO")):
					steer = int(OS.get_environment("STEER"))
				race.step(CarSim.INPUT_ACCELERATE | steer)
				if OS.get_environment("DETAIL") != "" and flip == int(OS.get_environment("DETAIL")) and t >= int(OS.get_environment("FROM")) and t < int(OS.get_environment("TO")):
					var al := (Vector2(sim.position.x, sim.position.z + CarSim.Z_OFFSET) - center).dot(fwd)
					var hit0 := map.probe3(Vector3i(sim.wheels.whl1[0]), Vector3i(sim.wheels.whl1[0]))
					print("  t=%3d along=%6.0f y=%6.1f pitch=%6.1f roll=%6.1f mph=%3.0f plane=%d low=%s rc2=%s crash=%d head=%d ip=%s" % [t, al, sim.position.y, rad_to_deg(sim.pitch), rad_to_deg(sim.roll), sim.mph(), hit0.plane, hit0.low_flag, sim.wheels.rc2, sim.crash_state, sim.heading_units, sim.wheels._ip])
					for k in 4:
						var wpk: Vector3 = sim.wheels._wp[k] / 64.0
						print("      wheel %d at (%.0f, %.0f, %.0f) rel centre z %.0f" % [k, wpk.x, wpk.y, wpk.z, wpk.z - center.y])
				min_y = minf(min_y, sim.position.y)
				max_y = maxf(max_y, sim.position.y)
				max_pitch = maxf(max_pitch, absf(rad_to_deg(sim.pitch)))
				max_roll = maxf(max_roll, absf(rad_to_deg(sim.roll)))
				if sim.crash_state != 0 and crash_tick < 0:
					crash_tick = t
					kind = str(sim.crash_state)
			var along := (Vector2(sim.position.x, sim.position.z + CarSim.Z_OFFSET) - center).dot(fwd)
			print("%3d %s rot=%3d dir=%3d lane=%4.0f y %6.0f..%6.0f  pitch %5.1f roll %5.1f  crash %s  mph %3.0f  past centre %6.0f  final y %.0f" % [id, obj[0], obj[1], heading_units, lane, min_y, max_y, max_pitch, max_roll, ("t%d k%s %s" % [crash_tick, kind, sim.crash_why]) if crash_tick >= 0 else "-", sim.mph(), along, sim.position.y])
	quit()
