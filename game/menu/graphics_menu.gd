class_name GraphicsMenu
extends RefCounted
## The Options menu's Graphics page: Fullscreen, FPS counter and Done (kind 2
## dialog). A deviation: the original's shows show_graphic_levels_menu.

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
		var fps := game != null and game.settings.fps_counter()
		var text := "Graphics]}[Fullscreen: %s]}[FPS counter: %s]}[Done]" % [_on_off(on), _on_off(fps)]
		var greyed := [0 if can else 1, 0 if game != null else 1, 0]
		if greyed[initial] != 0:
			initial = 2
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		if pick == 0:
			game.toggle_fullscreen()
			await screen.frame()
		elif pick == 1:
			game.set_fps_counter(not fps)
		else:
			return null  # Done, Esc
		initial = pick
	return null


static func _on_off(on: bool) -> String:
	return "On" if on else "Off"
