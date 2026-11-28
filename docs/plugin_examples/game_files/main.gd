extends StuntsPlugin
## Game files example: GOLD, a copy of the Countach whose first paint job is
## gold, in the car menus. It is made from the player's own game files.

const GOLD := Color(0.85, 0.65, 0.1)


func _plugin_loaded() -> void:
	if not game_files.cars().any(func(car: Dictionary) -> bool: return car["id"] == "COUN"):
		fail("the game folder has no Countach")
		return
	if not game_files.copy_car("GOLD", "COUN", {"name": "Gold Countach", "short_name": "Gold"}):
		fail("the car GOLD could not be made")
		return
	var colors: Array[Color] = [GOLD]
	var gold := game_files.add_colors(colors)
	if gold < 0:
		fail("the material numbers are used up")
		return
	var to_gold := {}
	for material in CarPaint.FIRST_NEW:
		to_gold[material] = gold
	game_files.recolor_car("GOLD", to_gold, "paint", 0)
