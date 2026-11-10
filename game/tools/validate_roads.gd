extends SceneTree
## For road and corner elements whose wiki text names the block edges they join,
## checks which sides of the element's block the placed road mesh touches.
## Run: godot --headless --script res://tools/validate_roads.gd


func _init() -> void:
	var dir := ProjectSettings.globalize_path("res://../reference/restunts/stunts/")
	var d := StuntsData.load_dir(dir)
	var desc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/item_descriptions.json"))
	var ok := 0
	var bad := 0
	for key in desc:
		var id := int(key)
		if id == 0 or id >= TrackObjects.TABLE.size():
			continue
		var expected := _expected(desc[key])
		if expected.is_empty():
			continue
		var obj: Array = TrackObjects.TABLE[id]
		var shape: StuntsShape = d.shapes.get(obj[0])
		if shape == null:
			continue
		var half := _half_size(desc[key], int(obj[4]))
		var got := _touched_sides(shape, int(obj[1]), half, "raised" in desc[key])
		if got == expected:
			ok += 1
		else:
			bad += 1
			print("MISMATCH 0x%02X %s rot=%d span=%d: wiki=%s mesh=%s  (%s)" % [id, obj[0], obj[1], obj[4], expected, got, desc[key]])
	print("checked: ", ok + bad, " ok: ", ok, " mismatched: ", bad)
	quit()


## Sides the wiki text says the road joins, as a sorted string such as "NS".
func _expected(text: String) -> String:
	if "vertical" in text and "road" in text and "corner" not in text and "elevated" not in text:
		return "NS"
	if "horizontal" in text and "road" in text and "corner" not in text and "elevated" not in text:
		return "EW"
	var re := RegEx.create_from_string("connecting the (bottom|top) of a (?:four )?square(?: area)? to the (left|right)")
	var m := re.search(text)
	if m == null:
		return ""
	# The wiki's pictures are drawn in file order, so its "top" is south, as for terrain.
	var sides := ("N" if m.get_string(1) == "bottom" else "S") + ("W" if m.get_string(2) == "left" else "E")
	var chars := Array(sides.split(""))
	chars.sort()
	return "".join(chars)


## Half the block's width in original units: 1024 for a four-tile corner, 512 otherwise.
func _half_size(text: String, span: int) -> float:
	return 1024.0 if span == 3 else 512.0


func _touched_sides(shape: StuntsShape, rotation: int, half: float, raised: bool) -> String:
	var angle := TAU * float(rotation) / 1024.0
	var sides := {}
	for prim in shape.prims:
		if prim.type < 3 or prim.type > 10:
			continue
		for idx in prim.indices:
			var v := shape.verts[idx]
			if v.y > 30.0 and not raised:
				continue
			# Placement: rotate about Y by +angle; +X east, +Z south.
			var g := Vector3(v.x, v.y, v.z).rotated(Vector3.UP, angle)
			if g.x >= half - 12.0:
				sides["E"] = true
			if g.x <= -half + 12.0:
				sides["W"] = true
			if g.z >= half - 12.0:
				sides["S"] = true
			if g.z <= -half + 12.0:
				sides["N"] = true
	var keys := sides.keys()
	keys.sort()
	return "".join(keys)
