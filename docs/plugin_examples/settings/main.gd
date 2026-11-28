extends StuntsPlugin
## Settings example: "Race N" over each race, counted in a setting. The colour
## option is made from COLOURS; Reset count acts at once.

const COLOURS := {"White": Color.WHITE, "Yellow": Color.YELLOW, "Cyan": Color.CYAN}
## Design choice: the text's gap from the corner.
const MARGIN := Vector2(16, 16)

var _label: Label


func _plugin_loaded() -> void:
	settings.add("colour", {"type": "choice", "label": "Colour", "choices": COLOURS.keys(), "default": "White"})


func _race_start(_about: Dictionary) -> void:
	settings.set_value("races", int(settings.value("races", 0)) + 1)


func _race_scene(scene: Dictionary) -> void:
	_label = Label.new()
	_label.position = MARGIN
	views.add_overlay(scene, _label)


func _race_frame(_frame: Dictionary) -> void:
	if is_instance_valid(_label):
		_label.text = "Race %d" % int(settings.value("races", 0))
		_label.add_theme_font_size_override("font_size", int(settings.value("size")))
		_label.modulate = COLOURS[settings.value("colour")]


func _setting_changed(key: String, value: Variant) -> void:
	if key == "reset" and value:
		settings.set_value("races", 0)
		settings.set_value("reset", false)
