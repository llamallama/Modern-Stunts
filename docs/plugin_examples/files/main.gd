extends StuntsPlugin
## Files example: a tip from tips.txt over each race's first seconds. The
## data folder's next.txt keeps which tip comes next.

## Design choices: how long a tip shows, its text size and its corner gap.
const SHOW_SECONDS := 5.0
const FONT_SIZE := 28
const MARGIN := Vector2(16, 16)

var _tips := PackedStringArray()
var _label: Label


func _plugin_loaded() -> void:
	for line in files.read_text("tips.txt").split("\n", false):
		if not line.strip_edges().is_empty():
			_tips.append(line.strip_edges())
	if _tips.is_empty():
		fail("tips.txt is missing or has no tips")


func _race_scene(scene: Dictionary) -> void:
	var next := 0
	if files.has("next.txt", FilesApi.DATA):
		next = posmod(files.read_text("next.txt", FilesApi.DATA).to_int(), _tips.size())
	files.write_text("next.txt", str((next + 1) % _tips.size()))
	_label = Label.new()
	_label.text = _tips[next]
	_label.position = MARGIN
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	if not views.add_overlay(scene, _label):
		_label.free()


func _race_frame(frame: Dictionary) -> void:
	if is_instance_valid(_label) and float(frame["time"]) > SHOW_SECONDS:
		_label.queue_free()
