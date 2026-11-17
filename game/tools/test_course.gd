extends SceneTree
## Drives a test track (TRACK, a file in tracks/) from its start line for TICKS ticks, accelerating up to
## MAXMPH, and prints height and state for the ticks from FROM to TO. HEADING (radians, default 0) and LAT
## (units to the left of the usual 36) change the start; STEER=BITS adds those input bits from tick STEER_FROM.


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var car := CarData.load_car(dir, "COUN")
	var track := Track.load_file(ProjectSettings.globalize_path("res://../tracks/") + OS.get_environment("TRACK"))
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	var start := Vector2i.ZERO
	for r in 30:
		for c in 30:
			if TrackMap.START_ELEMENTS.has(map.item_at(c, r)):
				start = Vector2i(c, r)
	var race := Race.new(map, car)
	var sim := race.player
	var h := float(OS.get_environment("HEADING")) if OS.get_environment("HEADING") != "" else 0.0
	var fwd := Vector3(sin(h), 0, cos(h))
	var left := Vector3(cos(h), 0, -sin(h))
	var center := Vector3((start.x + 0.5) * 1024.0, 0, (start.y + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	race.place(center - fwd * 210.0 + left * (36.0 + float(OS.get_environment("LAT") if OS.get_environment("LAT") != "" else "0")), h)
	var maxmph := float(OS.get_environment("MAXMPH"))
	for t in int(OS.get_environment("TICKS")):
		var steer := int(OS.get_environment("STEER")) if OS.get_environment("STEER") != "" and t >= int(OS.get_environment("STEER_FROM")) else 0
		race.step((CarSim.INPUT_ACCELERATE if sim.mph() < maxmph else 0) | steer)
		if t >= int(OS.get_environment("FROM")) and t < int(OS.get_environment("TO")):
			print("t=%3d tile=(%d,%d) y=%6.1f pitch=%5.1f mph=%3.0f surf=%s crash=%d fall=%s wy=%s" % [t, floori(sim.position.x / 1024.0), floori((sim.position.z + CarSim.Z_OFFSET) / 1024.0), sim.position.y, rad_to_deg(sim.pitch), sim.mph(), sim.surface_whl, sim.crash_state, sim.wheel_fall, sim.wheel_y.map(func(v): return snappedf(v, 0.1))])
	quit()

