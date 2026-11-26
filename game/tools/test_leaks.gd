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
	var pose := TrackMap.start_pose(map.item_at)
	race.start_waiting(pose[0], pose[1])
	race.camera.start_game()
	for t in ticks:
		race.step(1)
	race.leave()
	var intro := IntroDrive.new(TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"]), car)
	for t in ticks:
		intro.step()
	return ""
