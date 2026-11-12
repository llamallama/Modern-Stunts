extends SceneTree


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	for id in ["COUN", "VETT", "PMIN", "FETR", "FLAG", "TERR", "MCMU", "CSIL", "LM02"]:
		var cdir := StuntsData.car_dir(dir, id)
		if not FileAccess.file_exists(cdir.path_join("CAR%s.RES" % id)):
			cdir = OS.get_environment("CARS_DIR")
		var s: StuntsShape = StuntsData.load_car_shape(cdir, id)
		print(id, " ground offset ", CarGround.offset(s))
	quit()
