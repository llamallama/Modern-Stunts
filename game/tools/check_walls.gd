extends HeadlessTool
## Walls of each element alone, probed via build_track_object (BtoVm), against
## the immediates seg004.asm's build_track_object writes to wallindex.

const ASM := "res://../reference/restunts/src/restunts/asmorig/seg004.asm"
## Many walls depend on which side of a line the previous position is, so each
## point is probed with the previous position at these offsets (x, z units).
const PREV_OFFSETS := [Vector2i(0, 0), Vector2i(100, 0), Vector2i(-100, 0), Vector2i(0, 100), Vector2i(0, -100), Vector2i(300, 0), Vector2i(-300, 0), Vector2i(0, 300), Vector2i(0, -300)]


func _init() -> void:
	var dir := OS.get_environment("STUNTS_DIR")
	var pre := ResFile.load_file(dir + "GAME.PRE")
	if pre == null:
		print("no GAME.PRE in STUNTS_DIR")
		finish(2)
		return
	var ids: Array = []
	if OS.get_environment("IDS") != "":
		for t in OS.get_environment("IDS").split(","):
			ids.append(int(t))
	else:
		for i in range(1, TrackObjects.TABLE.size()):
			if not str(TrackObjects.TABLE[i][0]).begins_with("?"):
				ids.append(i)
	var step := int(OS.get_environment("STEP")) if OS.get_environment("STEP") != "" else 32
	var heights: Array = []
	for h in (OS.get_environment("HEIGHTS") if OS.get_environment("HEIGHTS") != "" else "0").split(","):
		heights.append(int(h))
	var produced := {}  # wall index -> [element ids]
	var started := Time.get_ticks_msec()
	for id in ids:
		var obj: Array = TrackObjects.TABLE[id]
		var track := Track.new()
		track.items.resize(900)
		track.terrain.resize(900)
		var span: int = obj[4]
		var arow := 14
		track.items[arow * 30 + 14] = id
		if span & 1:
			track.items[(arow - 1) * 30 + 14] = 0xFE
		if span & 2:
			track.items[arow * 30 + 15] = 0xFF
		if span == 3:
			track.items[(arow - 1) * 30 + 15] = 0xFD
		var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
		var center: Vector2 = map._element_at(14, arow)[1]
		var walls := {}  # index -> {points, height, min, orient}
		var x0 := int(center.x) - 1024
		var z0 := int(center.y) - 1024
		for xi in range(0, 2049, step):
			for zi in range(0, 2049, step):
				for y in heights:
					var pos := Vector3i(x0 + xi, y, z0 + zi)
					for off in PREV_OFFSETS:
						var hit := map.probe3(pos, pos + Vector3i(off.x, 0, off.y))
						if hit.wall == TrackMap.NO_WALL:
							continue
						var key: int = hit.wall
						if not walls.has(key):
							walls[key] = {"points": 0, "height": hit.wall_height, "min": hit.wall_min, "orient": hit.wall_orientation, "start": hit.wall_start}
						walls[key].points += 1
		var keys := walls.keys()
		keys.sort()
		var parts := PackedStringArray()
		for k in keys:
			var w: Dictionary = walls[k]
			parts.append("%d(h%d..%d o%d n%d)" % [k, w.min, w.height, w.orient, w.points])
			if not produced.has(k):
				produced[k] = []
			produced[k].append(id)
		print("%3d %s span %d phys %d: %s" % [id, obj[0], span, obj[5], " ".join(parts) if not parts.is_empty() else "no wall"])
	# each terrain id alone: coasts, hills and lakes have walls too
	if OS.get_environment("IDS") == "":
		for t in range(1, 19):
			for item in [0, 4]:
				var track := Track.new()
				track.items.resize(900)
				track.terrain.resize(900)
				track.items[14 * 30 + 14] = item
				track.terrain[(29 - 14) * 30 + 14] = t
				var map := TrackMap.create(track, pre.chunks["wall"], pre.chunks["plan"])
				var center: Vector2 = map._element_at(14, 14)[1]
				var walls := {}
				var x0 := int(center.x) - 1024
				var z0 := int(center.y) - 1024
				for xi in range(0, 2049, step):
					for zi in range(0, 2049, step):
						var pos := Vector3i(x0 + xi, 0, z0 + zi)
						for off in PREV_OFFSETS:
							var hit := map.probe3(pos, pos + Vector3i(off.x, 0, off.y))
							if hit.wall != TrackMap.NO_WALL:
								walls[hit.wall] = walls.get(hit.wall, 0) + 1
								if not produced.has(hit.wall):
									produced[hit.wall] = []
								if not produced[hit.wall].has(1000 + t):
									produced[hit.wall].append(1000 + t)
				var keys2 := walls.keys()
				keys2.sort()
				print("T%02d item %d: %s" % [t, item, str(keys2)])
	print("probed %d elements in %.0f s" % [ids.size(), (Time.get_ticks_msec() - started) / 1000.0])
	# immediates the assembly writes to wallindex inside build_track_object
	var lines := FileAccess.get_file_as_bytes(ASM).get_string_from_ascii().split("\n")
	var literals := {}
	var computed := 0
	var re := RegEx.new()
	re.compile("^\\s*mov\\s+wallindex,\\s*([0-9A-Fa-f]+)h?\\b")
	var first := 0
	var last := lines.size() - 1
	for n in lines.size():
		if lines[n].begins_with("build_track_object proc"):
			first = n
		elif lines[n].begins_with("build_track_object endp"):
			last = n
	for n in range(first, last + 1):
		var line: String = lines[n]
		if "wallindex" in line and line.strip_edges().begins_with("mov"):
			var m := re.search(line)
			if m != null:
				var text := m.get_string(1)
				var value := text.hex_to_int() if line.contains(text + "h") else text.to_int()
				literals[value] = true
			else:
				computed += 1
	var lit_keys := literals.keys()
	lit_keys.sort()
	var missing := []
	for k in lit_keys:
		if k != 0xFFFF and not produced.has(k):
			missing.append(k)
	var extra := []
	for k in produced.keys():
		if not literals.has(k):
			extra.append(k)
	extra.sort()
	print("asm immediates: %d distinct (plus %d computed writes); never produced by any element: %s; produced but not an asm immediate: %s" % [lit_keys.size(), computed, str(missing), str(extra)])
	finish()
