extends StuntsPlugin
## Game files example: GOLD, a copy of the Countach whose first paint job is
## gold, in the car menus. It is made from the player's own game files.

const GOLD := Color(0.85, 0.65, 0.1)
## The original's materials are 0 to 128, as cars.md says.
const ORIGINAL_MATERIALS := 129


func _plugin_loaded() -> void:
	if not game_files.cars().any(func(car: Dictionary) -> bool: return car["id"] == "COUN"):
		fail("the game folder has no Countach")
		return
	if not game_files.copy_car("GOLD", "COUN", {"name": "Gold Countach", "short_name": "Gold"}):
		return
	var colors: Array[Color] = [GOLD]
	var gold := game_files.add_colors(colors)
	if gold < 0:
		return
	var to_gold := {}
	for material in ORIGINAL_MATERIALS:
		to_gold[material] = gold
	game_files.recolor_car("GOLD", to_gold, "paint", 0)
