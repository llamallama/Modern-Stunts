extends StuntsPlugin
## Menus example: an Extras entry that asks for a language, then greets the
## player and names the car picked for the next race.

const HELLO := {"English": "Hello", "French": "Bonjour", "Spanish": "Hola"}

var _menus: MenusApi


func _menus_ready(menus: MenusApi) -> void:
	_menus = menus
	menus.add_entry("extras", "greeting.hello", {"label": "Greeting", "run": _greet})


## Null takes the player back to the Extras menu.
func _greet(_menu: Object) -> Variant:
	var languages := PackedStringArray(HELLO.keys())
	var pick := await _menus.ask("Greet me in", languages)
	if pick >= 0:
		var car_id: String = _menus.race_setup()["car"]
		var car := game_files.cars().filter(func(c: Dictionary) -> bool: return c["id"] == car_id)
		var car_name: String = car[0]["name"] if not car.is_empty() else car_id
		await _menus.show_message("%s! Your next race is in the %s." % [HELLO[languages[pick]], car_name])
	return null
