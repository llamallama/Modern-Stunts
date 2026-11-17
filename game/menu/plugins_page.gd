class_name PluginsPage
extends RefCounted
## The Plugins page (not in the original): the Options menu's Plugins button, shown when any plugin
## is found. A kind 2 dialog (show_dialog, the original's look) titled "Plugins" listing every plugin
## PluginHost found, PER_PAGE at a time ("More" turns the page), each "name version: On" or "Off";
## a pick switches it in user://settings.cfg (saved at once), which takes effect at the next start
## ("at next start" until then). A plugin that can never load (PluginInfo.problem) is greyed with why;
## one on that did not load says "not loaded" and why (PluginInfo.skipped), one that took itself out
## "failed" and why (PluginInfo.failed). Done or Esc goes back. A plugin with settings
## (PluginInfo.options) asks first: Switch On / Off, Settings (its settings screen, screen
## "plugin_settings", PluginSettings) or Back.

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
	var pages := maxi(1, ceili(host.found.size() / float(PER_PAGE)))
	var page := 0
	var initial := -1
	while true:
		var infos := host.found.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		var text := "Plugins]}Changes take effect at the next start.]}"
		var greyed := []
		for info in infos:
			text += "[%s]" % fit(screen.font, _label(host, info))
			greyed.append(0 if info.problem.is_empty() else 1)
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
				host.set_enabled(info.id, not host.is_enabled(info.id))
				continue
			# a plugin with settings: switched, or its settings screen
			var r := await Dialog.show(screen, 2, true, "%s]}[Switch %s][Settings][Back]" % [fit(screen.font, _label(host, info)), "Off" if host.is_enabled(info.id) else "On"], -1, -1, Dialog.BORDER_COLOUR, [], 1)
			if r == 0:
				host.set_enabled(info.id, not host.is_enabled(info.id))
			elif r == 1:
				var settings: Object = menus.screens["plugin_settings"].call()
				settings.set("plugin", info)
				await settings.run(_config)
	return null


static func _label(host: PluginHost, info: PluginInfo) -> String:
	if not info.problem.is_empty():
		return "%s: %s" % [info.title(), info.problem]
	var on := host.is_enabled(info.id)
	if on != info.was_on:
		return "%s: %s at next start" % [info.title(), "On" if on else "Off"]
	if on and not info.failed.is_empty():
		return "%s: failed, %s" % [info.title(), info.failed]
	if on and info.plugin == null:
		return "%s: On, not loaded%s" % [info.title(), "" if info.skipped.is_empty() else ", " + info.skipped]
	return "%s: %s" % [info.title(), "On" if on else "Off"]


## A button's label from a plugin or its manifest: dialog control characters taken out, cut to
## LABEL_WIDTH pixels (also the Options menu's plugin buttons).
static func fit(font: GameFont, label: String) -> String:
	for c in ["[", "]", "{", "}", "@"]:
		label = label.replace(c, " ")
	if font.text_width(label) <= LABEL_WIDTH:
		return label
	while label.length() > 1 and font.text_width(label + "...") > LABEL_WIDTH:
		label = label.left(-1)
	return label + "..."
