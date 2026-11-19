extends HeadlessTool
## Runs the original's own camera code (translated from asmorig by tools/gen_bto.py and run in
## BtoVm) next to CameraRig on a scripted drive and compares them tick by tick:
##  - sub_2298C (seg005.asm): game_vec1 and field_3F7 after every tick;
##  - the camera part of update_frame (seg003.asm): position, heading and pitch for modes 1-3.
## Needs STUNTS_DIR with a trailing slash. Exit code 1 on any difference.


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var car := CarData.load_car(dir, "COUN")
	var track := Track.load_file(dir + "DEFAULT.TRK")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	if pre == null:
		print("no GAME.PRE in STUNTS_DIR")
		finish(2)
		return
	if track == null:
		print("cannot read the track")
		finish(2)
		return
	var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
	var vm := map.vm
	var race := Race.new(map, car)
	var sim := race.player
	var start := Vector3.ZERO
	for r in Track.SIZE:
		for c in Track.SIZE:
			if TrackMap.START_ELEMENTS.has(map.item_at(c, r)):
				start = Vector3((c + 0.5) * 1024.0, 0.0, (r + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	race.place(start + Vector3(36, 0, 210), PI)  # heading south is not the track's; the drive below goes where it goes
	vm.set_var("framespersec", CarSim.TICKS_PER_SECOND)
	vm.set_byte("followOpponentFlag", 0)
	vm.set_var("gameconfig.game_opponenttype", 0)
	vm.set_var("simd_player.car_height", car.car_height)
	var follow_bad := 0
	var pose_bad := [0, 0, 0, 0]
	var pose_worst := [0, 0, 0, 0]
	var ticks := 0
	var script := [[200, 1], [60, 1 | 4], [100, 1], [80, 1 | 8], [150, 1], [100, 2], [80, 0]]
	for part in script:
		for t in part[0]:
			var before_vec := race.camera.vec1
			var before_index := race.camera.path_index
			race.step(part[1])
			ticks += 1
			_load_state(vm, sim, before_vec, before_index)
			vm.run_camera_follow()
			var asm_vec := Vector3i(vm.get_var_at("state.game_vec1", 0), vm.get_var_at("state.game_vec1", 2), vm.get_var_at("state.game_vec1", 4))
			var asm_index := vm.get_byte("state.field_3F7")
			if asm_vec != race.camera.vec1 or asm_index != race.camera.path_index:
				follow_bad += 1
				if follow_bad <= 5:
					print("tick %d: follow differs: asm %s/%d port %s/%d" % [ticks, asm_vec, asm_index, race.camera.vec1, race.camera.path_index])
			for mode in range(1, 4):
				race.camera.mode = mode
				var port := race.camera.pose(sim)
				var asm := vm.run_camera_pose(mode)
				var d := (Vector3(port.pos) - Vector3(asm.pos)).length()
				var dh := absi(posmod(port.heading - asm.heading + 512, 1024) - 512)
				var dp := absi(posmod(port.pitch - asm.pitch + 512, 1024) - 512)
				var worst := maxi(int(d), maxi(dh, dp))
				pose_worst[mode] = maxi(pose_worst[mode], worst)
				if worst != 0:
					pose_bad[mode] += 1
					if pose_bad[mode] <= 3:
						print("tick %d mode %d: asm pos %s h %d p %d, port pos %s h %d p %d" % [ticks, mode, asm.pos, asm.heading, asm.pitch, port.pos, port.heading, port.pitch])
			race.camera.mode = 0
	print("%d ticks: sub_2298C differs on %d; pose differs on modes 1/2/3: %d / %d / %d (worst %d / %d / %d)" % [ticks, follow_bad, pose_bad[1], pose_bad[2], pose_bad[3], pose_worst[1], pose_worst[2], pose_worst[3]])
	finish(0 if follow_bad == 0 and pose_bad[1] + pose_bad[2] + pose_bad[3] == 0 else 1)


## Copies the port's state into the translated routines' data segment.
func _load_state(vm: BtoVm, sim: CarSim, vec1: Vector3i, index: int) -> void:
	var b := sim.wheels.body
	vm.set_dword("state.playerstate.car_posWorld1.lx", floori(b.x))
	vm.set_dword("state.playerstate.car_posWorld1.ly", floori(b.y))
	vm.set_dword("state.playerstate.car_posWorld1.lz", floori(b.z))
	vm.set_var_at("state.playerstate.car_rotate", 0, -sim.heading_units)
	vm.set_var_at("state.playerstate.car_rotate", 2, sim.wheels.rot_x)
	vm.set_var_at("state.playerstate.car_rotate", 4, sim.wheels.rot_z)
	vm.set_var("state.playerstate.car_crashBmpFlag", sim.crash_state)
	vm.set_var_at("state.playerstate.car_vec_unk3", 0, sim.guide.point.x)
	vm.set_var_at("state.playerstate.car_vec_unk3", 2, sim.guide.point.y)
	vm.set_var_at("state.playerstate.car_vec_unk3", 4, sim.guide.point.z)
	vm.set_var("state.playerstate.field_48", sim.guide.direction)
	vm.set_var("state.playerstate.field_B6", sim.guide.field_b6)
	vm.set_var("state.playerstate.car_trackdata3_index", sim.guide.path_index)
	vm.set_byte("state.field_45B", sim.guide.state45b)
	vm.set_byte("state.field_45C", sim.guide.state45c)
	vm.set_var("state.game_frame", sim.state.game_frame)
	vm.set_var_at("state.game_vec1", 0, vec1.x)
	vm.set_var_at("state.game_vec1", 2, vec1.y)
	vm.set_var_at("state.game_vec1", 4, vec1.z)
	vm.set_byte("state.field_3F7", index)
