class_name ExtrasMenu
extends RefCounted
## The Extras menu (not in the original): the Options menu's Extras button, which Game puts before
## Plugins when a plugin has added an entry to Menus.extras or added more Options buttons than the
## Options menu shows (Menus.OPTIONS_CAP); its entries are Menus.extras_entries, those buttons first
## (each run as on the Options menu, with an OptionsMenu), then Menus.extras (the main menu's five
## buttons are hit areas on a fixed picture, so plugin screens are reached from here; or a plugin
## replaces the main menu's picture and areas, Menus.main_picture / main_areas). A kind 2 dialog (show_dialog,
## the original's look) titled "Extras" over the Options menu's background, PER_PAGE entries at a
## time ("More" turns the page), then Done; labels as the Options menu's plugin buttons
## (PluginsPage.fit), an entry without a run Callable greyed. A pick awaits the entry's run(menu,
## config); what it returns other than null this menu returns (to the Options menu, which returns
## it: a ReplayFile is played), else the menu shows again. Done or Esc goes back. No flags.

const PER_PAGE := 10

var screen: MenuScreen
var menus: Menus


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(config: Dictionary) -> Variant:
	var page := 0
	var initial := 0
	while true:
		var entries := menus.extras_entries()  # anew each time: an entry's run may switch plugins
		var pages := maxi(1, ceili(entries.size() / float(PER_PAGE)))
		page = mini(page, pages - 1)
		var shown := entries.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		var text := "Extras]}"
		var greyed := []
		for entry: Dictionary in shown:
			var label: Variant = entry.get("label", entry.get("id", ""))
			text += "[%s]" % PluginsPage.fit(screen.font, str(menus.entry_call(entry, "label") if label is Callable else label))
			greyed.append(1 if _greyed(entry) else 0)
		text += "}"
		var more := -1
		if pages > 1:
			more = greyed.size()
			text += "[More (page %d of %d)]" % [page + 1, pages]
			greyed.append(0)
		var done := greyed.size()
		text += "[Done]"
		greyed.append(0)
		if initial < 0 or initial >= greyed.size() or greyed[initial] != 0:
			initial = greyed.find(0)
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		if pick < 0 or pick == done:
			return null
		initial = pick
		if pick == more:
			page = (page + 1) % pages
			continue
		var entry: Dictionary = shown[pick]
		if entry.get("run") is Callable and greyed[pick] == 0:
			var result: Variant = await menus.entry_run(entry, "run", [self, config])
			if result != null:
				return result
			draw_back()
	return null


## The Options menu's background (its colour, MISC's "gstu" and "gver"), after an entry's screen.
func draw_back() -> void:
	OptionsMenu.new(menus)._draw_back(ResFile.load_file(screen.data_dir.path_join("MISC.PRE")))


func _greyed(entry: Dictionary) -> bool:
	if not (entry.get("run") is Callable):
		return true
	var greyed: Variant = entry.get("greyed", false)
	return bool(menus.entry_call(entry, "greyed")) if greyed is Callable else bool(greyed)
