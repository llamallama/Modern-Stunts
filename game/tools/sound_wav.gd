extends HeadlessTool
## Drives DEFAULT.TRK (or TRACK, a file in tracks/) at full throttle for TICKS ticks (default 200) with
## the original's sound running (Sound) and writes what it plays to OUT (a WAV, to listen to) and every
## byte the sound code sends to the card to PORTS (a text file, one `sample port value` line each): the
## check of the sound engine and the drivers. CRASH=TICK crashes the car at that tick; STEER=BITS adds
## those input bits from tick 60; HIT=TICK plays a wall hit then, and a hard landing 40 ticks later
## (audio_unk3). BACKEND=native (default) or gd: the machine the sound runs in (the two must write the
## same PORTS file). SONG=TITL|SLCT|VICT|OVER also plays that song of the menus from the start
## (file_load_audiores). CARD=ad (default) or mt: the sound card (--sound).

func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var car := CarData.load_car(dir, "COUN")
	var track_name := OS.get_environment("TRACK")
	var track := Track.load_file(dir + "DEFAULT.TRK" if track_name == "" else ProjectSettings.globalize_path("res://../tracks/") + track_name)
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
	# TrackView._reset_car: 210 units behind the start tile's centre, 36 to the left, facing its way
	var col := 15
	var row := 15
	var angle := 512
	for r in Track.SIZE:
		for c in Track.SIZE:
			var id := map.item_at(c, r)
			if TrackMap.START_ELEMENTS.has(id):
				col = c
				row = r
				angle = TrackMap.START_ELEMENTS[id]
	var race := Race.new(map, car)
	var heading := angle * TAU / 1024.0
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var left := Vector3(cos(heading), 0.0, -sin(heading))
	var center := Vector3((col + 0.5) * 1024.0, 0.0, (row + 0.5) * 1024.0 - CarSim.Z_OFFSET)
	race.place(center - fwd * 210.0 + left * 36.0, heading)
	var t0 := Time.get_ticks_usec()
	var backend := OS.get_environment("BACKEND")
	var ports := OS.get_environment("PORTS")
	var card := OS.get_environment("CARD") if OS.get_environment("CARD") != "" else "ad"
	var sound := Sound.new(dir, Sound.GD if backend == "gd" else Sound.NATIVE, ports != "", card)
	print("driver ok: ", sound.ok, " in ", (Time.get_ticks_usec() - t0) / 1000, " ms")
	sound.begin_race(race)
	var song := OS.get_environment("SONG")
	if song != "":
		sound.play_song("skid" + song.to_lower(), "skidms", song)
	var frames := PackedVector2Array()
	var per_tick := sound.sample_rate / CarSim.TICKS_PER_SECOND
	var ticks := int(OS.get_environment("TICKS")) if OS.get_environment("TICKS") != "" else 200
	var steer_env := OS.get_environment("STEER")
	var crash_env := OS.get_environment("CRASH")
	var hit_env := OS.get_environment("HIT")
	t0 = Time.get_ticks_usec()
	var hits := 0
	var crashes := 0
	var in_tick := 0
	var in_render := 0
	for t in ticks:
		var steer := int(steer_env) if steer_env != "" and t >= 60 else 0
		race.step((CarSim.INPUT_ACCELERATE if t >= 20 else 0) | steer)
		if crash_env != "" and t == int(crash_env):
			race.player.crash(1, "sound_wav")
		if hit_env != "" and t == int(hit_env):
			race.state.sound_events.append([RaceState.SOUND_HIT, 0, 0x11])  # a wall
		if hit_env != "" and t == int(hit_env) + 40:
			race.state.sound_events.append([RaceState.SOUND_HIT, 0, 0x21])  # a hard landing
		for e in race.state.sound_events:
			if e[0] == RaceState.SOUND_HIT:
				hits += 1
				print("t=%d hit field_CF=%x" % [t, e[2]])
			else:
				crashes += 1
		var a := Time.get_ticks_usec()
		sound.tick(race)
		var b := Time.get_ticks_usec()
		frames.append_array(sound.render(per_tick))
		in_tick += b - a
		in_render += Time.get_ticks_usec() - b
		if t % 20 == 0:
			print("t=%d rpm=%d gear=%d" % [t, race.player.currpm, race.player.current_gear])
	var took := (Time.get_ticks_usec() - t0) / 1000.0
	print("%d ticks (%.1f s of game) in %.0f ms; audio_carstate %.0f ms, timer callbacks and chip %.0f ms" % [ticks, ticks / float(CarSim.TICKS_PER_SECOND), took, in_tick / 1000.0, in_render / 1000.0])
	if ports != "":
		var log := sound.port_log()
		var lines := PackedStringArray()
		for i in range(0, log.size(), 3):
			lines.append("%d %x %x" % [log[i], log[i + 1], log[i + 2]])
		var f := FileAccess.open(ports, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
		f.close()
		print("port writes ", log.size() / 3)
	if OS.get_environment("OUT") == "":
		finish()
		return
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sound.sample_rate
	wav.stereo = true
	var data := PackedByteArray()
	data.resize(frames.size() * 4)
	var peak := 0.0
	for i in frames.size():
		peak = maxf(peak, maxf(absf(frames[i].x), absf(frames[i].y)))
		data.encode_s16(i * 4, int(clampf(frames[i].x, -1.0, 1.0) * 32767.0))
		data.encode_s16(i * 4 + 2, int(clampf(frames[i].y, -1.0, 1.0) * 32767.0))
	wav.data = data
	wav.save_to_wav(OS.get_environment("OUT"))
	print("peak ", peak, " hits ", hits, " crashes ", crashes)
	finish()
