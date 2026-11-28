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
		var car: String = _menus.race_setup()["car"]
		await _menus.show_message("%s! Your next race is in the %s." % [HELLO[languages[pick]], car])
	return null
