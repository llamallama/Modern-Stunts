extends StuntsPlugin
## Road texture plugin: grain on the asphalt faces of the track, through the
## track surface step (views.set_track_surface).

var _surface: GDScript


func _plugin_loaded() -> void:
	_surface = files.load_script("surface.gd")
	if _surface == null:
		fail("its surface script did not load")
		return
	if not views.set_track_surface({"code": _surface.code()}):
		log_warning("another plugin textures the track: no road texture")
