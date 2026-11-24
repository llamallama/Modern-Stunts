class_name PluginsPage
extends RefCounted
## The Plugins page (not in the original): each found plugin On/Off, switched
## live and saved at once; one with settings asks Switch, Settings or Back.

const PER_PAGE := 10
## The widest label in pixels, so the box stays on the 320-pixel screen.
const LABEL_WIDTH := 260

var screen: MenuScreen
var menus: Menus


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(_config: Dictionary) -> Variant:
	var host: PluginHost = menus.game.plugins
	if host == null:
		return null
	var fresh := host.discover_new()
	if not fresh.is_empty():
		await host.load_waiting(fresh)
	var pages := maxi(1, ceili(host.found.size() / float(PER_PAGE)))
	var page := 0
	var initial := -1
	while true:
		var infos := host.found.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		pages = maxi(1, ceili(host.found.size() / float(PER_PAGE)))
		var text := "Plugins]}"
		var greyed := []
		for info in infos:
			text += "[%s]" % fit(screen.font, _label(host, info))
			greyed.append(0 if info.problem.is_empty() and host.switch_problem(info).is_empty() else 1)
		text += "}"
		var more := -1
		if pages > 1:
			more = greyed.size()
			text += "[More (page %d of %d)]" % [page + 1, pages]
			greyed.append(0)
		var done := greyed.size()
		text += "[Done]"
		greyed.append(0)
		if initial == -2:
			initial = more  # still on More after turning the page
		if initial < 0 or initial >= greyed.size() or greyed[initial] != 0:
			initial = greyed.find(0)
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, initial)
		if pick < 0 or pick == done:
			return null
		initial = pick
		if pick == more:
			page = (page + 1) % pages
			initial = -2
		elif greyed[pick] == 0:
			var info: PluginInfo = infos[pick]
			if info.options.is_empty() or not menus.screens.has("plugin_settings"):
				await host.switch(info, not host.is_enabled(info.id))
				continue
			# a plugin with settings: switched, or its settings screen
			var r := await Dialog.show(screen, 2, true, "%s]}[Switch %s][Settings][Back]" % [fit(screen.font, _label(host, info)), "Off" if host.is_enabled(info.id) else "On"], -1, -1, Dialog.BORDER_COLOUR, [], 1)
			if r == 0:
				await host.switch(info, not host.is_enabled(info.id))
			elif r == 1:
				await menus.with_screen("plugin_settings", func(settings: Object) -> Variant:
					settings.set("plugin", info)
					return await settings.run(_config))
	return null


static func _label(host: PluginHost, info: PluginInfo) -> String:
	if not info.problem.is_empty():
		return "%s: %s" % [info.title(), info.problem]
	var on := host.is_enabled(info.id)
	var why := host.switch_problem(info)
	if not why.is_empty():
		return "%s: %s, %s" % [info.title(), "On" if on else "Off", why]
	if on != info.was_on:
		return "%s: %s at next start" % [info.title(), "On" if on else "Off"]
	if on and not info.failed.is_empty():
		return "%s: failed, %s" % [info.title(), info.failed]
	if on and info.plugin == null:
		return "%s: On, not loaded%s" % [info.title(), "" if info.skipped.is_empty() else ", " + info.skipped]
	return "%s: %s" % [info.title(), "On" if on else "Off"]


## A plugin's label without dialog control characters, cut to LABEL_WIDTH
## pixels (also the Options menu's plugin buttons).
static func fit(font: GameFont, label: String) -> String:
	for c in ["[", "]", "{", "}", "@"]:
		label = label.replace(c, " ")
	var cut := label.length() > LABEL_WIDTH
	label = label.left(LABEL_WIDTH)  # bounds the work; a glyph can be 0 wide
	if not cut and font.text_width(label) <= LABEL_WIDTH:
		return label
	var lo := 1  # the longest prefix that fits with "...", by bisection
	var hi := label.length()
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if font.text_width(label.left(mid) + "...") <= LABEL_WIDTH:
			lo = mid
		else:
			hi = mid - 1
	return label.left(lo) + "..."
