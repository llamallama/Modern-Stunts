class_name GraphicsMenu
extends RefCounted
## The Options menu's Graphics page: Fullscreen On/Off and Done (kind 2 dialog).
## A deviation: the original's Graphics shows show_graphic_levels_menu.

var screen: MenuScreen
var menus: Menus


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(_config: Dictionary) -> Variant:
	var initial := 0
	while true:
		var game := menus.game
		var can := game != null and DisplayServer.get_name() != "headless"
		var on := can and game.is_fullscreen()
		var text := "Graphics]}[Fullscreen: %s]}[Done]" % ("On" if on else "Off")
		var greyed := [0 if can else 1, 0]
		if greyed[initial] != 0:
			initial = 1
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		if pick != 0:
			return null  # Done, Esc
		game.toggle_fullscreen()
		await screen.frame()
		initial = 0
	return null
