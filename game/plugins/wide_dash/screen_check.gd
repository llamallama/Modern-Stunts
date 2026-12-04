extends RefCounted
## The device check that plugin.cfg names. A 4:3 or narrower screen leaves
## no sides to fill. Headless, with no screen at all, the device suits.


func _init(done: Callable) -> void:
	var count := DisplayServer.get_screen_count()
	for screen in count:
		var size := DisplayServer.screen_get_size(screen)
		if size.x * 3 > size.y * 4:
			done.call("")
			return
	done.call("" if count == 0 else "every screen is 4:3 or narrower")
