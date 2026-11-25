class_name UpdatedGraphics
extends RefCounted
## DEVIATION: Chocolate's upscaled menu, portrait and horizon pictures, set as
## the game's own (owner ""), so a plugin's picture for the same shape wins.

const ASSETS := "res://assets/updated_graphics"
const MENUS := [
	["SDMSEL.PVS", "scrn", "menus/main.png"],
	["SDCSEL.PVS", "stop", "menus/showroom.png"],
	["SDOSEL.PVS", "scrn", "menus/opponent.png"],
]
const SCENES := ["desert", "tropical", "alpine", "city", "country"]
## The photo's box inside the opponent tile, in original pixels; photo-only
## pictures are this size times HIRES.
const PORTRAIT_LEFT := 2
const PORTRAIT_TOP := 2
const PORTRAIT_INNER := Vector2i(74, 79)
## The opponent number's palette colour and the cell that holds it.
const DIGIT_COLOR := 39
const DIGIT_RECT := Rect2i(66, 4, 6, 9)
const HIRES := Bitmap8.HIRES


## Returns how many pictures it set.
static func register(views: ViewRegistry, dir: String, palette: PackedColorArray) -> int:
	var found := 0
	var opponent: Image = null
	for m: Array in MENUS:
		var chunk := _original(dir, m[0], m[1])
		var image := _find(m[2])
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
		var image := _find("opponents/%s.png" % id)
		if chunk.is_empty() or image == null:
			continue
		var picture := _portrait(StuntsSprite.parse(chunk), image, palette)
		if picture != null:
			views.set_picture(chunk, picture, "")
			found += 1
	for i in SCENES.size():
		for strip: String in Horizon.STRIPS:
			var chunk := _original(dir, Horizon.NAMES[i] + ".PVS", strip)
			var image := _find("skyboxes/%s-%s.png" % [SCENES[i], strip])
			if chunk.is_empty() or image == null:
				continue
			views.set_picture(chunk, image, "")
			found += 1
	return found


## Keyed by the vanilla chunk, so a shape a plugin replaced keeps its look.
static func _original(dir: String, file: String, id: String) -> PackedByteArray:
	var res := ResFile.from_bytes(GameFiles.read_vanilla_first(dir.path_join(file)))
	if res == null or not res.chunks.has(id):
		return PackedByteArray()
	return res.chunks[id]


static func _find(relative: String) -> Image:
	var texture := load(ASSETS.path_join(relative)) as Texture2D
	if texture == null:
		push_warning("%s is missing; the original's picture is drawn." % ASSETS.path_join(relative))
		return null
	return texture.get_image()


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


## The opponent picture's part under the clip; the clip's own pixels outside it.
static func _clip_picture(clip: StuntsSprite, opponent: Image, palette: PackedColorArray) -> Image:
	var out := _doubled(clip, palette)
	var src := Rect2i(Vector2i(clip.pos_x, clip.pos_y) * HIRES, Vector2i(clip.width, clip.height) * HIRES)
	out.blit_rect(_rgba(opponent), src, Vector2i.ZERO)
	return out


## `image` is the whole tile or its photo alone; the red number stays original.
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
