class_name PluginSettings
extends RefCounted
## A plugin's settings screen (not in the original), from the Plugins page's Settings: its options
## (PluginInfo.options, from plugin.cfg's [options] or StuntsPlugin.declare_option) as a kind 2
## dialog (show_dialog, the original's look) titled "<name> Settings", PER_PAGE at a time ("More"
## turns the page), each "label: value", then Done. A pick changes the value and saves it at once
## (GameSettings, [plugin.<id>], as StuntsPlugin.get_option reads it), then the option_changed hook
## (PluginHost.HOOKS) runs:
##   bool    On / Off switched
##   choice  the next choice (round to the first after the last)
##   int     a kind 2 dialog "label: value" with Lower, Higher (by its step, kept to min and max)
##           and Done
##   key     a box asks for a key; the next key pressed is kept by its name (OS.get_keycode_string,
##           as InputRouter's bindings name keys), Esc or a device's menu Esc keeps the one there
## Done or Esc goes back. No flags.

const PER_PAGE := 10

var screen: MenuScreen
var menus: Menus
## The plugin whose settings these are (set before run).
var plugin: PluginInfo


func _init(owner: Menus) -> void:
	menus = owner
	screen = owner.screen


func run(_config: Dictionary) -> Variant:
	if plugin == null or plugin.options.is_empty():
		return null
	var settings := menus.game.settings
	var pages := maxi(1, ceili(plugin.options.size() / float(PER_PAGE)))
	var page := 0
	var initial := 0
	while true:
		var shown := plugin.options.slice(page * PER_PAGE, (page + 1) * PER_PAGE)
		var text := "%s Settings]}" % PluginsPage.fit(screen.font, plugin.name)
		for spec: Dictionary in shown:
			text += "[%s]" % PluginsPage.fit(screen.font, "%s: %s" % [spec["label"], _shown(spec, value(spec))])
		text += "}"
		var more := -1
		var count := shown.size()
		if pages > 1:
			more = count
			count += 1
			text += "[More (page %d of %d)]" % [page + 1, pages]
		var done := count
		text += "[Done]"
		var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, [], clampi(initial, 0, done))
		if pick < 0 or pick == done:
			return null
		initial = pick
		if pick == more:
			page = (page + 1) % pages
			continue
		var spec: Dictionary = shown[pick]
		var before: Variant = value(spec)
		var after: Variant = await _change(spec, before)
		if after != before:
			settings.set_plugin_option(plugin.id, spec["key"], after)
			if menus.game.plugins != null:
				menus.game.plugins.call_hook("option_changed", [plugin.id, str(spec["key"]), after])
	return null


## Option `spec`'s value as kept, the declared default when none is (or one of another type).
func value(spec: Dictionary) -> Variant:
	var v: Variant = menus.game.settings.plugin_option(plugin.id, spec["key"], spec["default"])
	match str(spec["type"]):
		"bool":
			return v if v is bool else spec["default"]
		"choice":
			return v if v is String and v in spec["choices"] else spec["default"]
		"int":
			return clampi(int(v), spec["min"], spec["max"]) if v is int or v is float else spec["default"]
	return v if v is String else spec["default"]


## The value as the list shows it.
static func _shown(spec: Dictionary, v: Variant) -> String:
	match str(spec["type"]):
		"bool":
			return "On" if v else "Off"
		"key":
			return str(v) if str(v) != "" else "none"
	return str(v)


## The value after a pick on the option.
func _change(spec: Dictionary, v: Variant) -> Variant:
	match str(spec["type"]):
		"bool":
			return not v
		"choice":
			var choices: PackedStringArray = spec["choices"]
			return choices[(choices.find(v) + 1) % choices.size()]
		"int":
			var n := int(v)
			var focus := 1
			while true:
				var text := "%s: %d]}[Lower][Higher][Done]" % [PluginsPage.fit(screen.font, str(spec["label"])), n]
				var greyed := [1 if n <= int(spec["min"]) else 0, 1 if n >= int(spec["max"]) else 0, 0]
				if greyed[focus] != 0:
					focus = 2
				var pick := await Dialog.show(screen, 2, true, text, -1, -1, Dialog.BORDER_COLOUR, greyed, focus)
				if pick < 0 or pick == 2:
					return n
				focus = pick
				n = clampi(n + (int(spec["step"]) if pick == 1 else -int(spec["step"])), int(spec["min"]), int(spec["max"]))
		"key":
			var text := "%s]Press a key (Esc keeps %s).]" % [PluginsPage.fit(screen.font, str(spec["label"])), _shown(spec, v)]
			Dialog.show(screen, 0, true, text, -1, -1, Dialog.BORDER_COLOUR)
			await screen.check_input()
			var catcher := KeyCatcher.new()
			screen.add_child(catcher)
			while catcher.code < 0:
				await screen.frame()
				# a device's menu Esc (InputRouter: the controller plugin's cancel) keeps the key too
				if screen.input != null and MenuScreen.KEY_ESC_CODE in screen.input.take_codes():
					catcher.code = KEY_ESCAPE
			var key := catcher.code
			catcher.queue_free()
			Dialog.restore_saved(screen)
			await screen.check_input()
			return v if key == KEY_ESCAPE else OS.get_keycode_string(key)
	return v


## The next key pressed, before the screen reads it (a child's _input comes first).
class KeyCatcher extends Node:
	## The key's keycode once pressed, -1 until then.
	var code := -1

	func _input(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key == null or not key.pressed or key.echo:
			return
		var pressed := key.keycode if key.keycode != KEY_NONE else key.physical_keycode
		if pressed in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
			return
		get_viewport().set_input_as_handled()
		set_process_input(false)
		code = pressed
