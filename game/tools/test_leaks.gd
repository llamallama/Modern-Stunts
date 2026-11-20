extends HeadlessTool
## Runs a race and the intro drive several times; fails when the object count
## after the last round is above the second's (the first fills caches).


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var rounds := maxi(3, int(OS.get_environment("ROUNDS")) if OS.get_environment("ROUNDS") != "" else 6)
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 600
	var opp := int(OS.get_environment("OPP")) if OS.get_environment("OPP") != "" else 1
	var counts := PackedInt64Array()
	for r in rounds:
		var problem := _round(dir, ticks, opp)
		if problem != "":
			print(problem)
			finish(2)
			return
		counts.append(int(Performance.get_monitor(Performance.OBJECT_COUNT)))
		print("round %d: %d objects" % [r + 1, counts[r]])
	var grew := counts[rounds - 1] - counts[1]
	print("%d objects more after round %d than after round 2" % [grew, rounds])
	finish(1 if grew > 0 else 0)


## One race and one intro drive of `ticks` each; "" or what could not load.
func _round(dir: String, ticks: int, opp: int) -> String:
	var pre := ResFile.load_file(dir + "GAME.PRE")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	var car := CarData.load_car(dir, "COUN")
	if pre == null or track == null or car == null:
		return "cannot read GAME.PRE, DEFAULT.TRK or the Countach in STUNTS_DIR"
	var driver: OpponentData = null
	var opp_car: CarData = null
	if opp != 0:
		driver = OpponentData.load_driver(dir, opp)
		opp_car = CarData.load_car(dir, "COUN")
		if driver == null:
			return "cannot read opponent %d" % opp
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	var race := Race.new(map, car, driver, opp_car)
	# as TrackView._reset_car: 210 behind the start tile's centre, 36 to the left
	var col := 15
	var row := 15
	var angle := 512
	for rr in Track.SIZE:
		for c in Track.SIZE:
			var id := map.item_at(c, rr)
			if TrackMap.START_ELEMENTS.has(id):
				col = c
				row = rr
				angle = TrackMap.START_ELEMENTS[id]
	var heading := angle * TAU / 1024.0
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var left := Vector3(cos(heading), 0.0, -sin(heading))
	var center := Vector3((col + 0.5) * 1024.0, 0.0, (row + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	race.start_waiting(center - fwd * 210.0 + left * 36.0, heading)
	race.camera.start_game()
	for t in ticks:
		race.step(1)
	race.leave()
	var intro := IntroDrive.new(TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"]), car)
	for t in ticks:
		intro.step()
	return ""
