extends StuntsPlugin
## Example of menus and data: an Extras entry, [options] via option_changed,
## data/'s MAIN.RES "wai" text, and car XCOU copied from the Countach in code.

## What option_changed told it last: [key, value].
var last_change := []


func _plugin_loaded() -> void:
	if get_option("copy_car"):
		_copy_car("COUN", "XCOU")


## A new car leaves this out of the sim plugins; replacing a car's "simd" would
## not. Copies CAR .RES (new "edes"), ST .P3S and STDA / STDB .PVS.
func _copy_car(from: String, to: String) -> void:
	var car := game_file("CAR%s.RES" % from)
	if car.is_empty():
		fail("no CAR%s.RES in the game folder" % from)
		return
	add_file("CAR%s.RES" % to, car)
	add_chunk("CAR%s.RES" % to, "edes", "From a plugin]Lamborghini Countach]]A copy made at start]of the game's own car.]".to_ascii_buffer())
	for pair in [["ST", ".P3S"], ["STDA", ".PVS"], ["STDB", ".PVS"]]:
		var bytes := game_file("%s%s%s" % [pair[0], from, pair[1]])
		if not bytes.is_empty():
			add_file("%s%s%s" % [pair[0], to, pair[1]], bytes)


func _menus_ready(menus: Menus) -> void:
	menus.add_extra({
		"id": "menus_data.greet",
		"label": "Example greeting",
		"run": func(menu: ExtrasMenu, _config: Dictionary) -> Variant:
			var text := ""
			for i in int(get_option("times")):
				text += "%s from a plugin!]" % get_option("greeting")
			await Dialog.show(menu.screen, 1, true, text, -1, -1, Dialog.BORDER_COLOUR)
			return null,
	})


func _option_changed(plugin_id: String, key: String, value: Variant) -> void:
	if plugin_id == info.id:
		last_change = [key, value]
		log_info("%s is now %s (the car copy takes effect at the next start)" % [key, value] if key == "copy_car" else "%s is now %s" % [key, value])
