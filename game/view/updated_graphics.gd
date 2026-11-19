class_name UpdatedGraphics
extends RefCounted
## Chocolate Stunts' AI upscaled pictures (its HyperVision artwork: c/hires/menu_artwork.c,
## opponent_portrait_artwork.c and skybox_hires.c; not in the original, a DEVIATION) drawn in place of
## the original's whenever the game folder has them: Game registers them at launch as the game's own
## pictures (ViewRegistry.set_picture, owner ""), so a plugin's picture for the same shape wins. The
## images are never shipped: they are read from Chocolate's own folders put in the game folder:
##   menus/main.png       640x400, SDMSEL.PVS "scrn" (the main menu)
##   menus/showroom.png   640x206, SDCSEL.PVS "stop" (the car menu's showroom)
##   menus/opponent.png   640x364, SDOSEL.PVS "scrn" (the opponent menu); its part under the clipboard
##                        also drawn for SDOSEL.PVS "clip" where the clip is opaque (the overlay
##                        menu_background_draw_overlay draws), the clip's own pixels doubled outside it
##   opponents/game/oppN.png  160x166 (the whole tile) or 148x158 (its photo), SDOSEL.PVS "oppN" for
##                        drivers 1 to 6: the photo's 148x158 at (4, 4) over the original tile doubled,
##                        the red number (index 39 within columns 66-71, rows 4-12) kept as the original's
##   skyboxes/<scene>-<strip>.png  the horizons at four times their size: <scene> desert, tropical,
##                        alpine, city or country (DESERT.PVS ... COUNTRY.PVS, the skybox byte's order),
##                        <strip> scen, sce2, sce3 or sce4; the race's horizon draws them (Horizon.sharp)
## A file missing or of another size is left out (the original's picture stays). Each picture is keyed
## by the original's shape (GameFiles.read_vanilla_first), so a shape a plugin replaced keeps the
## plugin's look. No flags or env vars.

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


## The pictures of game folder `dir` there put in `views`, `palette` the game's; how many.
static func register(views: ViewRegistry, dir: String, palette: PackedColorArray) -> int:
	var found := 0
	var opponent: Image = null
	for m: Array in MENUS:
		var chunk := _original(dir, m[0], m[1])
		var image := _find(dir, m[2])
		if chunk.is_empty() or image == null:
			continue
		views.set_picture(chunk, image, "")
		found += 1
		if m[0] == "SDOSEL.PVS":
			opponent = image
	if opponent != null:
		var clip := _original(dir, "SDOSEL.PVS", "clip")
		if not clip.is_empty():
			views.set_picture(clip, _clip_picture(StuntsSprite.parse(clip), opponent, palette), "")
	for n in range(1, 7):
		var id := "opp%d" % n
		var chunk := _original(dir, "SDOSEL.PVS", id)
		var image := _find(dir, "opponents/game/%s.png" % id)
		if chunk.is_empty() or image == null:
			continue
		var picture := _portrait(StuntsSprite.parse(chunk), image, palette)
		if picture != null:
			views.set_picture(chunk, picture, "")
			found += 1
	for i in SCENES.size():
		for strip: String in Horizon.STRIPS:
			var chunk := _original(dir, Horizon.NAMES[i] + ".PVS", strip)
			var image := _find(dir, "skyboxes/%s-%s.png" % [SCENES[i], strip])
			if chunk.is_empty() or image == null:
				continue
			views.set_picture(chunk, image, "")
			found += 1
	return found


## Chunk `id` of the game folder's own `file` (no plugin's layer), empty when it has none.
static func _original(dir: String, file: String, id: String) -> PackedByteArray:
	var res := ResFile.from_bytes(GameFiles.read_vanilla_first(dir.path_join(file)))
	if res == null or not res.chunks.has(id):
		return PackedByteArray()
	return res.chunks[id]


## Image `relative` of the game folder, null when it has none (a warning when it cannot be read).
static func _find(dir: String, relative: String) -> Image:
	var path := dir.path_join(relative)
	if not FileAccess.file_exists(path):
		return null
	var image := Image.new()
	if image.load(path) != OK:
		push_warning("%s is not an image the game can read; left out." % path)
		return null
	return image


## `sprite` doubled in `palette` (each pixel a HIRES x HIRES block).
static func _doubled(sprite: StuntsSprite, palette: PackedColorArray) -> Image:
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
static func _clip_picture(clip: StuntsSprite, opponent: Image, palette: PackedColorArray) -> Image:
	var out := _doubled(clip, palette)
	var src := Rect2i(Vector2i(clip.pos_x, clip.pos_y) * HIRES, Vector2i(clip.width, clip.height) * HIRES)
	out.blit_rect(_rgba(opponent), src, Vector2i.ZERO)
	return out


## Driver `sprite`'s tile with the photo of `image` (the whole tile or its photo alone), null for
## another size.
static func _portrait(sprite: StuntsSprite, image: Image, palette: PackedColorArray) -> Image:
	var tile := Vector2i(sprite.width, sprite.height) * HIRES
	var inner := PORTRAIT_INNER * HIRES
	var at := Vector2i(PORTRAIT_LEFT, PORTRAIT_TOP) * HIRES
	var src: Rect2i
	if image.get_size() == tile:
		src = Rect2i(at, inner)
	elif image.get_size() == inner:
		src = Rect2i(Vector2i.ZERO, inner)
	else:
		push_warning("an opponent picture is %dx%d, not %dx%d or %dx%d; left out." % [image.get_width(), image.get_height(), tile.x, tile.y, inner.x, inner.y])
		return null
	var out := _doubled(sprite, palette)
	out.blit_rect(_rgba(image), src, at)
	var red: Color = palette[DIGIT_COLOR]
	for py in range(DIGIT_RECT.position.y, DIGIT_RECT.end.y):
		for px in range(DIGIT_RECT.position.x, DIGIT_RECT.end.x):
			if py < sprite.height and px < sprite.width and sprite.pixels[py * sprite.width + px] == DIGIT_COLOR:
				out.fill_rect(Rect2i(Vector2i(px, py) * HIRES, Vector2i(HIRES, HIRES)), red)
	return out
