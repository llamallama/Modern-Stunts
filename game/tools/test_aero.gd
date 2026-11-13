extends SceneTree
## Runs the original's setup_aero_trackdata (seg001.asm, translated by tools/gen_bto.py, run in BtoVm)
## on the `simd` chunk of every car in the game folder (the original cars), for the player's and the opponent's table, and compares the 64 words of
## air resistance with CarData.aero_table (as the 16 bit words update_car_speed uses).
## Env: STUNTS_DIR (trailing slash). Exit code 1 on any difference.


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var vm := BtoVm.new()
	var cars := 0
	var bad := 0
	for f in DirAccess.get_files_at(dir):
		if not (f.begins_with("CAR") and f.ends_with(".RES") and f.length() == 11):
			continue
		var id := f.substr(3, 4)
		var car_dir := dir
		var res := ResFile.load_file(car_dir.path_join(f))
		if res == null or not res.chunks.has("simd"):
			continue
		var car := CarData.load_car(car_dir, id)
		cars += 1
		for opponent in [false, true]:
			var asm := vm.aero_table(res.chunks["simd"], opponent)
			var diffs := []
			for i in 64:
				var port := BtoVm._to_signed(car.aero_table[i] & 0xFFFF, 16)
				if asm[i] != port:
					diffs.append("[%d] asm %d port %d" % [i, asm[i], car.aero_table[i]])
			if not diffs.is_empty():
				bad += 1
				print("%s %s: %d words differ: %s" % [id, "opponent" if opponent else "player", diffs.size(), ", ".join(diffs.slice(0, 4))])
	print("%d cars, %d tables differ" % [cars, bad])
	quit(0 if bad == 0 and cars > 0 else 1)
