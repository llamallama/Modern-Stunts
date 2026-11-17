extends StuntsPlugin
## A car from the data layer: car "HARL", the Countach (COUN) of the game folder copied under a new
## id at start (copy_car: CARHARL.RES, STHARL.P3S, STDAHARL.PVS, STDBHARL.PVS), with its own name,
## short name and car-menu text, and its paint recoloured as a harlequin check (repaint_car): in each
## of its shape's paint jobs the body's polygons (CarPaint's part "paint") alternate between that
## paint's own colour and a jester's colour of its own, a colour the palette lacks (CarPaint.add_color;
## another of the car's paints when the new colours are taken). The same handling and the same
## dashboards. No flags or env vars.

const FROM := "COUN"
const TO := "HARL"
const TEXT := "Harlequin Edition]Lamborghini Countach]]Mid Engine, RW Drive]Painted by a jester]in a check of its own.]Honks not included.]Price on request]"
## The jester's colour for each paint job, in turn.
const JESTER := [Color(0.55, 0.1, 0.75), Color(1.0, 0.8, 0.1), Color(0.05, 0.7, 0.65), Color(0.95, 0.35, 0.6),
	Color(0.2, 0.85, 0.2), Color(0.1, 0.25, 0.9), Color(1.0, 0.5, 0.0), Color(0.95, 0.95, 0.95)]
## Without new colours, paint job p's checks take paint (p + SHIFT)'s colour.
const SHIFT := 3


func _plugin_loaded() -> void:
	if not copy_car(FROM, TO, {"name": "Harlequin Countach", "short_name": "Harl", "text": TEXT}):
		fail("no Countach (CAR%s.RES, ST%s.P3S) in the game folder" % [FROM, FROM])
		return
	var jester := []
	for c: Color in JESTER:
		jester.append(CarPaint.add_color(c))
	# every other body polygon of each chunk (car0-car2), counted per chunk
	var counts := {}
	var check := func(prim: Dictionary) -> PackedByteArray:
		var mats: PackedByteArray = (prim["materials"] as PackedByteArray).duplicate()
		if prim["part"] != "paint" or not (prim["type"] >= 3 and prim["type"] <= 10):
			return mats
		var n: int = counts.get("n", 0)
		counts["n"] = n + 1
		if n % 2 == 1:
			var old := mats.duplicate()
			for p in mats.size():
				var colour: int = jester[p % jester.size()]
				mats[p] = colour if colour >= 0 else old[(p + SHIFT) % old.size()]
		return mats
	var changed := 0
	for chunk in ["car0", "car1", "car2"]:
		counts["n"] = 0
		changed += maxi(0, repaint_car(TO, check, PackedStringArray([chunk])))
	log_info("car %s: %d body polygons repainted" % [TO, changed])
