extends StuntsPlugin
## An example of the menus and resources layer: an Extras menu entry (Menus.extras) that greets as
## its settings say, the settings themselves (plugin.cfg's [options]: bool, choice, int, key) heard
## through option_changed, MAIN.RES's "wai" text from data/ (plugin.cfg's data), and the car
## "XCOU" made from code: the Countach's files from the game folder (game_file) under a new id,
## with its own description chunk (add_chunk). A new car leaves the plugin out of the sim plugins;
## replacing CARCOUN.RES's "simd" would make it one. No flags or env vars.

## What option_changed told it last: [key, value].
var last_change := []


func _plugin_loaded() -> void:
	if get_option("copy_car"):
		_copy_car("COUN", "XCOU")


## Car `from`'s files of the game folder as car `to`: its CAR .RES with a new "edes", its shape
## (ST .P3S) and its dashboards (STDA / STDB .PVS).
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
			text += "Horn key: %s]" % get_option("horn")
			await Dialog.show(menu.screen, 1, true, text, -1, -1, Dialog.BORDER_COLOUR)
			return null,
	})


func _option_changed(plugin_id: String, key: String, value: Variant) -> void:
	if plugin_id == info.id:
		last_change = [key, value]
		log_info("%s is now %s (the car copy takes effect at the next start)" % [key, value] if key == "copy_car" else "%s is now %s" % [key, value])
