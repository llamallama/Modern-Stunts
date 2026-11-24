class_name FpsCounter
extends CanvasLayer
## DEVIATION: the frames per second in the window's top right corner, over
## races and menus, in the menu font as intro_draw_text draws (Hud._show_text).

## In the original's pixels, from the window's top and right edges.
const MARGIN := 2
const SHADOW := 0
const COLOUR := 15

var _screen: MenuScreen
var _sprite := TextureRect.new()
var _drawn := []


## Its font and palette are the menu screen's, reread when files change.
func _init(screen: MenuScreen) -> void:
	_screen = screen
	layer = ViewRegistry.POST_LAYER + 1  # the post passes leave it as drawn
	_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sprite)
	show_counter(false)


func show_counter(on: bool) -> void:
	visible = on
	set_process(on)


func _process(_delta: float) -> void:
	var font := _screen.font
	if font == null:
		return
	var text := "%d FPS" % roundi(Engine.get_frames_per_second())
	var key := [text, font, _screen.palette]
	if key != _drawn:
		_drawn = key
		_sprite.texture = ImageTexture.create_from_image(_picture(font, text))
	var view := get_viewport().get_visible_rect().size
	var pixel := Vector2(view.y / 240.0, view.y / 200.0)  # 320x200 stretched to 4:3
	_sprite.size = Vector2(_sprite.texture.get_size()) * pixel
	_sprite.position = Vector2(view.x - _sprite.size.x - MARGIN * pixel.x, MARGIN * pixel.y)


## The text in COLOUR over its SHADOW one pixel right and down.
func _picture(font: GameFont, text: String) -> Image:
	var w := font.text_width(text) + 2
	var h := font.height() + 2
	var indices := Image.create(w, h, false, Image.FORMAT_LA8)
	font.draw_text(indices, text, 1, 1, SHADOW)
	font.draw_text(indices, text, 0, 0, COLOUR)
	var palette := _screen.palette
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for py in h:
		for px in w:
			var t := indices.get_pixel(px, py)
			var index := roundi(t.r * 255.0)
			if t.a > 0.5 and index < palette.size():
				out.set_pixel(px, py, palette[index])
	return out
