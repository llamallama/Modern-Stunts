extends StuntsPlugin
## The Updated 2D Graphics plugin (res://plugins/updated_2d/, off until switched on: plugin.cfg's
## default_on; not in the original): Chocolate Stunts' AI upscaled pictures (its HyperVision artwork,
## c/hires/menu_artwork.c, opponent_portrait_artwork.c and skybox_hires.c) drawn in place of the
## original's in the menus and on the race's horizon (ViewRegistry.set_picture). No flags, env vars
## or options.
## The images are not shipped: they are read from Chocolate's own folders put in the game folder or
## in this plugin's data folder (user://plugin_data/updated_2d/), the first found:
##   menus/main.png       640x400, SDMSEL.PVS "scrn" (the main menu)
##   menus/showroom.png   640x206, SDCSEL.PVS "stop" (the car menu's showroom)
##   menus/opponent.png   640x364, SDOSEL.PVS "scrn" (the opponent menu); its part under the clipboard
##                        also drawn for SDOSEL.PVS "clip" where the clip is opaque (the overlay
##                        menu_background_draw_overlay draws), the clip's own pixels doubled outside it
##   opponents/game/oppN.png  160x166 (the whole tile) or 148x158 (its photo), SDOSEL.PVS "oppN" for
##                        drivers 1 to 6: the photo's 148x158 at (4, 4) over the original tile doubled,
##                        the red number (index 39 within columns 66-71, rows 4-12) kept as the original's
## The race's horizon is drawn at any tilt, as Chocolate draws it (SkyView.continuous: the strips on
## the tilted horizon line, where the original draws them in steps or leaves them out), with or
## without the pictures. The pictures are read in _menus_ready (before the title, or at once when
## switched on live).
##   skyboxes/<scene>-<strip>.png  the horizons at four times their size: <scene> desert, tropical,
##                        alpine, city or country (DESERT.PVS ... COUNTRY.PVS, the skybox byte's order),
##                        <strip> scen, sce2, sce3 or sce4 (c/hires/skybox_hires.c); the race's horizon
##                        draws them (Horizon.sharp), its sky, ground and clouds as they are
## A file missing or of another size is left out (the original's picture stays); with none found
## the plugin warns once. Each picture is keyed by the original's shape (GameFiles.read_vanilla_first),
## so a shape another plugin replaced keeps that plugin's picture.

const MENUS := [
	["SDMSEL.PVS", "scrn", "menus/main.png"],
	["SDCSEL.PVS", "stop", "menus/showroom.png"],
	["SDOSEL.PVS", "scrn", "menus/opponent.png"],
]
const SCENES := ["desert", "tropical", "alpine", "city", "country"]
const PORTRAIT_LEFT := 2
const PORTRAIT_TOP := 2
const PORTRAIT_INNER := Vector2i(74, 79)
const DIGIT_COLOR := 39
const DIGIT_RECT := Rect2i(66, 4, 6, 9)
const HIRES := Bitmap8.HIRES


func _plugin_loaded() -> void:
	game.views.replace("sky_view", _tilted_sky, info.id)


## The race's horizon kept at any tilt (SkyView.continuous).
func _tilted_sky(view: TrackView, base: Callable) -> SkyView:
	var sky: SkyView = base.call(view)
	sky.continuous = true
	return sky


func _menus_ready(_menus: Menus) -> void:
	var found := 0
	var opponent: Image = null
	for m: Array in MENUS:
		var chunk := _original(m[0], m[1])
		var image := _find(m[2])
		if chunk.is_empty() or image == null:
			continue
		game.views.set_picture(chunk, image, info.id)
		found += 1
		if m[0] == "SDOSEL.PVS":
			opponent = image
	if opponent != null:
		var clip := _original("SDOSEL.PVS", "clip")
		if not clip.is_empty():
			game.views.set_picture(clip, _clip_picture(StuntsSprite.parse(clip), opponent), info.id)
	for n in range(1, 7):
		var id := "opp%d" % n
		var chunk := _original("SDOSEL.PVS", id)
		var image := _find("opponents/game/%s.png" % id)
		if chunk.is_empty() or image == null:
			continue
		var picture := _portrait(StuntsSprite.parse(chunk), image)
		if picture != null:
			game.views.set_picture(chunk, picture, info.id)
			found += 1
	for i in SCENES.size():
		for strip: String in Horizon.STRIPS:
			var chunk := _original(Horizon.NAMES[i] + ".PVS", strip)
			var image := _find("skyboxes/%s-%s.png" % [SCENES[i], strip])
			if chunk.is_empty() or image == null:
				continue
			game.views.set_picture(chunk, image, info.id)
			found += 1
	if found == 0:
		log_warning("none of Chocolate Stunts' menus/, opponents/game/ or skyboxes/ pictures found in %s or %s" % [game.data_dir(), data_dir()])


## Chunk `id` of the game folder's own `file` (no plugin's layer), empty when it has none.
func _original(file: String, id: String) -> PackedByteArray:
	var res := ResFile.from_bytes(GameFiles.read_vanilla_first(game.data_dir().path_join(file)))
	if res == null or not res.chunks.has(id):
		return PackedByteArray()
	return res.chunks[id]


## Image `relative` from the game folder, else this plugin's data folder; null when neither has it.
func _find(relative: String) -> Image:
	for dir in [game.data_dir(), data_dir()]:
		if dir != "" and FileAccess.file_exists(dir.path_join(relative)):
			return load_image(dir.path_join(relative))
	return null


## `sprite` doubled in the game's palette (each pixel a HIRES x HIRES block).
func _doubled(sprite: StuntsSprite) -> Image:
	var palette := game.palette()
	var small := Image.create(sprite.width, sprite.height, false, Image.FORMAT_RGBA8)
	for py in sprite.height:
		for px in sprite.width:
			var v := sprite.pixels[py * sprite.width + px]
			small.set_pixel(px, py, palette[v] if v < palette.size() else Color.BLACK)
	small.resize(sprite.width * HIRES, sprite.height * HIRES, Image.INTERPOLATE_NEAREST)
	return small


static func _rgba(image: Image) -> Image:
	var out := image.duplicate() as Image
	if out.is_compressed():
		out.decompress()
	out.convert(Image.FORMAT_RGBA8)
	return out


## The clip: the opponent picture's part under it, its own pixels doubled where that runs out.
func _clip_picture(clip: StuntsSprite, opponent: Image) -> Image:
	var out := _doubled(clip)
	var src := Rect2i(Vector2i(clip.pos_x, clip.pos_y) * HIRES, Vector2i(clip.width, clip.height) * HIRES)
	out.blit_rect(_rgba(opponent), src, Vector2i.ZERO)
	return out


## Driver `sprite`'s tile with the photo of `image` (the whole tile or its photo alone), null for
## another size.
func _portrait(sprite: StuntsSprite, image: Image) -> Image:
	var tile := Vector2i(sprite.width, sprite.height) * HIRES
	var inner := PORTRAIT_INNER * HIRES
	var at := Vector2i(PORTRAIT_LEFT, PORTRAIT_TOP) * HIRES
	var src: Rect2i
	if image.get_size() == tile:
		src = Rect2i(at, inner)
	elif image.get_size() == inner:
		src = Rect2i(Vector2i.ZERO, inner)
	else:
		log_warning("an opponent picture is %dx%d, not %dx%d or %dx%d; left out." % [image.get_width(), image.get_height(), tile.x, tile.y, inner.x, inner.y])
		return null
	var out := _doubled(sprite)
	out.blit_rect(_rgba(image), src, at)
	var red := game.palette()[DIGIT_COLOR]
	for py in range(DIGIT_RECT.position.y, DIGIT_RECT.end.y):
		for px in range(DIGIT_RECT.position.x, DIGIT_RECT.end.x):
			if py < sprite.height and px < sprite.width and sprite.pixels[py * sprite.width + px] == DIGIT_COLOR:
				out.fill_rect(Rect2i(Vector2i(px, py) * HIRES, Vector2i(HIRES, HIRES)), red)
	return out
