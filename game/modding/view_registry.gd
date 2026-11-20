class_name ViewRegistry
extends RefCounted
## What the race's picture is made of, as tables plugins add to or replace entries in (Game.views; not
## in the original). Plugins fill it in _plugin_loaded or menus_ready, before the first race; a race
## (TrackView) reads it when it is made. With nothing added or replaced every entry is today's code and
## the picture is the vanilla one. Nothing here reaches the simulation: races and replays stay the same.
## No flags or env vars.
##
## Entries (ENTRIES): name -> a Callable that makes the object, given the entry's arguments. The default
## is today's class. replace(name, make) puts `make` in its place; `make` gets the same arguments and,
## last, the entry it replaced (a Callable taking those arguments), so it can wrap it: make the default
## object and change it, or return its own. What it returns must be the entry's class or extend it (a
## plugin's car renderer `extends CarView`, its sky `extends SkyView`); anything else warns and the
## default is used. TrackMesh and ShapeMesh themselves are never changed: a plugin swaps the whole
## entry ("track_mesh", "shape_mesh") for a class of its own. The renderers draw the menus' 3D too
## (the car menus' car, the track menu's preview, the title's shapes: renderer()); the other entries
## are the race's.
## A plugin's car (car_view) extends CarView: its setup() calls super.setup(), which sets node (a
## MeshInstance3D the race places and hides) and shape (the explosion's), and then may clear node.mesh
## and the wheels' and lines' children and hang its own model under node.
## Track models (set_element_model, set_terrain_model): a plugin's own 3D model for a track element id
## (the id the original draws, after a slope's substitution) or a terrain id; that tile's original
## drawing is left out, every other id keeps it. make(info) returns a Node3D, placed where the
## original's shape sits and turned as it (ShapeMesh.SCALE: 0.01 per original unit, a tile 10.24);
## info is a read-only Dictionary: id, track_id (the track file's), terrain, col, row (from the south),
## rotation (1/1024 turns, to the left), height (original units), position (Vector3), span (bit 1 two
## tiles east, bit 0 two rows). On a plugin track piece's tiles (TrackRegistry) info also has plugin,
## piece and stand_in; its own model is set_piece_model's under "plugin/piece" (add_piece's model
## puts it there), which a renderer can replace or wrap (piece_model_of); a piece without one is
## drawn as its stand-in's element id (set_element_model's, else the original's).
## Cameras (add_camera): plugin cameras after the original's four, which the camera key (C) and the
## replay panel's camera button go through: 0, 1, 2, 3, then the plugin cameras in the order added,
## then 0 again. A plugin camera has a String id (never one of the original's numbered modes) and acts
## as the original's mode `like` (default 2) everywhere the game reads the mode (the sound, the replay
## panel, the cockpit's car hiding, the idle demo's next mode), so nothing kept or recorded ever holds
## a plugin camera.
## Post-process (add_pass): full-screen passes over the final picture (the race, its overlays and the
## menus), lowest order first: each a ShaderMaterial on a full-screen ColorRect reading the picture so
## far (hint_screen_texture), on CanvasLayer POST_LAYER under Game. No pass: no layer at all. A pass
## runs where its scope says: SCOPE_RACE while a race's picture is on screen (the drive, the replay
## panel over it, the idle demo), SCOPE_MENUS while it is not (the menus' own screens, the evaluation),
## SCOPE_BOTH always (Game tells which, each frame). Each frame every pass's material gets the uniforms
## original_size (vec2 320, 200: the original's screen), window_scale (vec2: window pixels per
## original pixel, vh / 240 across and vh / 200 down, as the menus and the Hud draw) and original_rect
## (vec4 x, y, width, height: where the 320x200 picture lies in the window, its middle 4:3 at the top);
## a shader declares those it reads (original_rect), and gets nothing else from them.
## Race container (set_race_container): a plugin's Callable(view: TrackView) -> Control or null, called
## as each race's view goes into the window (Game): a Control goes there in the view's place, holding
## it (in a SubViewport of its own world, say) and any other views of the same race
## (TrackView.add_seat_view); null leaves the view alone in the window, as without one. One plugin at a
## time. The plugins' hooks see the race's own view only (a seat view's picture: seat_frame).
## Pictures (set_picture): a 2D shape of the game files drawn sharper, in the menus' pictures (Bitmap8,
## at twice the size) and on the horizon (Horizon's strips, at the picture's own size). Keyed by the
## shape chunk's own bytes (a plugin passes the original's, so a picture another plugin replaced keeps
## its own look); StuntsSprite.parse attaches the image to every shape it makes of those bytes
## (sprite.hires). The image is the shape at a whole number of times its width and height, the same
## across and down (any other size warns and is left out), in fixed colours (the palette never touches
## it); where the shape is transparent it stays so.
## Layers of the picture, back to front: the sky (CanvasLayer -1, behind the 3D scene), the 3D scene
## (the track, cars and a plugin's nodes in PluginViews.root, by depth), the race's 2D overlay (Hud,
## CanvasLayer 0), the plugins' overlays (PluginViews.overlay(order), above the Hud, by order), the menus
## and the replay panel (MenuScreen, CanvasLayer 1), then the post-process passes (POST_LAYER).

## CanvasLayer of the post-process passes, over everything the game draws.
const POST_LAYER := 100
## A post-process pass's scope (add_pass): where it runs.
const SCOPE_BOTH := "both"
const SCOPE_RACE := "race"
const SCOPE_MENUS := "menus"
const SCOPES := [SCOPE_BOTH, SCOPE_RACE, SCOPE_MENUS]
## Game's registry (set when the menus start), which the menus' renderers come from; null on the
## direct way to a race.
static var current: ViewRegistry
## The entries: name -> its class, what its Callable gets, what it is.
const ENTRIES := {
	"sky_view": {"base": "SkyView", "args": "view: TrackView", "doc": "the horizon and clouds (skybox_op)"},
	"hud": {"base": "Hud", "args": "view: TrackView", "doc": "the race's 2D overlay: dashboard picture, timer, texts, cracks, water, explosion"},
	"dashboard": {"base": "Dashboard", "args": "car_dir: String, car_id: String, car: CarData", "doc": "the cockpit's dashboard picture and the 3D view's rows it leaves (null: none)"},
	"track_scenery": {"base": "TrackScenery", "args": "view: TrackView", "doc": "the track's shapes placed in the scene (the whole track drawing)"},
	"car_view": {"base": "CarView", "args": "view: TrackView, index: int", "doc": "a race car's drawing (0 the player, 1 the opponent), placed at its interpolated pose each frame"},
	"debris_view": {"base": "DebrisView", "args": "view: TrackView", "doc": "the pieces of a crashed car or a hit sign"},
	"track_mesh": {"base": "TrackMesh", "args": "data: StuntsData", "doc": "the track shapes' meshes and materials"},
	"shape_mesh": {"base": "ShapeMesh", "args": "data: StuntsData", "doc": "the cars' and crash pieces' meshes and materials, and the colours"},
	"lighting": {"base": "RaceLighting", "args": "view: TrackView", "doc": "the 3D scene's environment, lights and the default drawings' materials"},
}
const _NONE := []

## name -> the Callable making it now.
var _entries := {}
## name -> today's Callable.
var _defaults := {}
## name -> the plugin that replaced it last ("" the game).
var _owners := {}
## name -> [[make, owner], ...]: the replacements in the order made, each wrapping the one before.
var _layers := {}
## Element and terrain id -> [[make, owner], ...]: the last set is drawn, an earlier one back when the
## last one's plugin is switched off.
var _element_models := {}
var _terrain_models := {}
## "plugin/piece" (TrackRegistry.key) -> [[make, owner], ...]: plugin track pieces' models.
var _piece_models := {}
## The plugin cameras: {id, label, like, place, owner}.
var cameras: Array[Dictionary] = []
## set_race_container's {make, owner}, {} without.
var race_container := {}
## hash(original bytes) -> [[original bytes, image, owner, prepared image or null], ...]: the pictures, the last set drawn.
var _pictures := {}
## The post-process passes, sorted: {id, material, order, owner, seq, scope}.
var passes: Array[Dictionary] = []
var _seq := 0
var _post_parent: Node
var _post_layer: CanvasLayer
## Game's Callable() -> bool: a race's picture is on screen (the passes' scope).
var _race_shown := Callable()


func _init() -> void:
	_defaults = {
		"sky_view": func(view: TrackView) -> SkyView: return SkyView.new(view),
		"hud": func(view: TrackView) -> Hud: return Hud.new(view),
		"dashboard": func(car_dir: String, car_id: String, car: CarData) -> Dashboard: return Dashboard.load_for(car_dir, car_id, car),
		"track_scenery": func(view: TrackView) -> TrackScenery: return TrackScenery.new(view),
		"car_view": func(_view: TrackView, _index: int) -> CarView: return CarView.new(),
		"debris_view": func(_view: TrackView) -> DebrisView: return DebrisView.new(),
		"track_mesh": func(data: StuntsData) -> TrackMesh: return TrackMesh.new(data),
		"shape_mesh": func(data: StuntsData) -> ShapeMesh: return ShapeMesh.new(data),
		"lighting": func(_view: TrackView) -> RaceLighting: return RaceLighting.new(),
	}
	_entries = _defaults.duplicate()


## Entry `entry` made by `make` from now on (`make` gets the entry's arguments, then the Callable it
## replaces), for plugin `owner`; false, with a warning, for a name not in ENTRIES.
func replace(entry: String, make: Callable, owner := "") -> bool:
	if not ENTRIES.has(entry):
		push_warning("%sno view entry named \"%s\"; not replaced." % [_tag(owner), entry])
		return false
	var layers: Array = _layers.get(entry, [])
	layers.append([make, PluginHost.owner_or(owner)])
	_layers[entry] = layers
	_rebuild(entry)
	return true


## Entry `entry`'s Callable: today's, wrapped by each replacement in turn.
func _rebuild(entry: String) -> void:
	var fn: Callable = _defaults[entry]
	var layers: Array = _layers.get(entry, _NONE)
	for layer: Array in layers:
		fn = (layer[0] as Callable).bind(fn)
	_entries[entry] = fn
	if layers.is_empty():
		_owners.erase(entry)
		_layers.erase(entry)
	else:
		_owners[entry] = layers[-1][1]


## Everything plugin `owner` put here gone (switched off, PluginHost.switch): its replacements (the
## entries rebuilt from today's with the others' wraps), its models (an earlier one drawn again), its
## cameras and its passes.
func remove_owner(owner: String) -> void:
	for entry: String in _layers.keys():
		_layers[entry] = _layers[entry].filter(func(l: Array) -> bool: return l[1] != owner)
		_rebuild(entry)
	for table: Dictionary in [_element_models, _terrain_models, _piece_models]:
		for k: Variant in table.keys():
			table[k] = table[k].filter(func(m: Array) -> bool: return m[1] != owner)
			if table[k].is_empty():
				table.erase(k)
	for k: Variant in _pictures.keys():
		_pictures[k] = _pictures[k].filter(func(m: Array) -> bool: return m[2] != owner)
		if _pictures[k].is_empty():
			_pictures.erase(k)
	cameras = cameras.filter(func(c: Dictionary) -> bool: return c["owner"] != owner)
	if race_container.get("owner", "") == owner:
		race_container = {}
	var before := passes.size()
	passes = passes.filter(func(p: Dictionary) -> bool: return p["owner"] != owner)
	if passes.size() != before:
		_build_post()


## Renderer `entry` ("shape_mesh" or "track_mesh") for `data` from Game's registry, today's without one.
static func renderer(entry: String, data: StuntsData) -> Object:
	if current != null:
		return current.make(entry, [data])
	return ShapeMesh.new(data) if entry == "shape_mesh" else TrackMesh.new(data)


## Entry `entry` is not today's.
func replaced(entry: String) -> bool:
	return _owners.has(entry)


## Entry `entry`'s object for `args`; today's when the one made is not of the entry's class (a
## dashboard may be null).
func make(entry: String, args := []) -> Object:
	var obj: Variant = (_entries[entry] as Callable).callv(args)
	if not _owners.has(entry) or _fits(entry, obj):
		return obj
	push_warning("%sview entry %s: made %s, not a %s; the game's own used." % [_tag(_owners[entry]), entry, type_string(typeof(obj)) if not (obj is Object) else (obj as Object).get_class(), ENTRIES[entry]["base"]])
	return (_defaults[entry] as Callable).callv(args)


func _fits(entry: String, obj: Variant) -> bool:
	if obj == null:
		return entry == "dashboard"
	if not (obj is Object):
		return false
	var script := (obj as Object).get_script() as Script
	var want: String = ENTRIES[entry]["base"]
	while script != null:
		if script.get_global_name() == want:
			return true
		script = script.get_base_script()
	return false


## The 2D shape whose chunk bytes are `original` drawn as `image` in the menus' pictures (see the
## header), for plugin `owner`.
func set_picture(original: PackedByteArray, image: Image, owner := "") -> void:
	var key := hash(original)
	var list: Array = _pictures.get(key, [])
	list.append([original, image, PluginHost.owner_or(owner), null])
	_pictures[key] = list


## The picture set for the shape `sprite` parsed from `data` (RGBA8, a whole number of times its size,
## alpha 0 where it is transparent), null when none is.
func picture_for(data: PackedByteArray, sprite: StuntsSprite) -> Image:
	if _pictures.is_empty():
		return null
	var list: Array = _pictures.get(hash(data), _NONE)
	for i in range(list.size() - 1, -1, -1):
		var entry: Array = list[i]
		if entry[0] != data:
			continue
		if entry[3] == null:
			entry[3] = _prepare(entry[1], sprite, entry[2])
		return entry[3] if entry[3] is Image else null
	return null


## `image` as picture_for gives it for `sprite`, false when it is not a whole number of times the
## shape's size.
static func _prepare(image: Image, sprite: StuntsSprite, owner: String) -> Variant:
	var k := image.get_width() / sprite.width if image != null and sprite.width > 0 else 0
	var w := sprite.width * k
	var h := sprite.height * k
	if k < 1 or image.get_width() != w or image.get_height() != h:
		push_warning("%sa picture for a %dx%d shape must be a whole number of times its size; left out." % [_tag(owner), sprite.width, sprite.height])
		return false
	var out := image.duplicate() as Image
	if out.is_compressed():
		out.decompress()
	out.convert(Image.FORMAT_RGBA8)
	var rgba := out.get_data()
	var row := w * 4
	for py in sprite.height:
		for px in sprite.width:
			var a := 0 if sprite.pixels[py * sprite.width + px] == StuntsSprite.TRANSPARENT else 255
			var at := py * k * row + px * k * 4 + 3
			for j in k:
				for i in k:
					rgba[at + j * row + i * 4] = a
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)


## Track element `id`'s drawing made by `make(info) -> Node3D` (see the header), for plugin `owner`.
func set_element_model(id: int, make: Callable, owner := "") -> void:
	_push(_element_models, id, make, owner)


## Terrain `id`'s drawing made by `make(info) -> Node3D`, for plugin `owner`.
func set_terrain_model(id: int, make: Callable, owner := "") -> void:
	_push(_terrain_models, id, make, owner)


## Plugin track piece `piece_key` ("plugin/piece")'s drawing made by `make(info) -> Node3D`, for
## plugin `owner`.
func set_piece_model(piece_key: String, make: Callable, owner := "") -> void:
	_push(_piece_models, piece_key, make, owner)


func _push(table: Dictionary, key: Variant, make: Callable, owner: String) -> void:
	var list: Array = table.get(key, [])
	list.append([make, PluginHost.owner_or(owner)])
	table[key] = list


## The model drawn of `table`'s `key`: [make, owner] (the last set), [] none.
static func _top(table: Dictionary, key: Variant) -> Array:
	var list: Array = table.get(key, _NONE)
	return list[-1] if not list.is_empty() else _NONE


## The make callable of piece `piece_key`'s model (to wrap it), an empty Callable for none.
func piece_model_of(piece_key: String) -> Callable:
	var entry: Array = _top(_piece_models, piece_key)
	return entry[0] if not entry.is_empty() else Callable()


func has_models() -> bool:
	return not _element_models.is_empty() or not _terrain_models.is_empty() or not _piece_models.is_empty()


## The plugin's node for element (`terrain` false) or terrain `id` at `info`, null when it has none
## (the original's drawing then).
func model(terrain: bool, id: int, info: Dictionary) -> Node3D:
	var entry: Array = _top(_terrain_models if terrain else _element_models, id)
	return _make(entry, info, "%s model %d" % ["terrain" if terrain else "element", id])


## The node of plugin track piece `piece_key`'s model at `info`, null when it has none (its stand-in's
## drawing then).
func piece_model(piece_key: String, info: Dictionary) -> Node3D:
	return _make(_top(_piece_models, piece_key), info, "track piece %s" % piece_key)


func _make(entry: Array, info: Dictionary, what: String) -> Node3D:
	if entry.is_empty() or not (entry[0] as Callable).is_valid():
		return null
	info.make_read_only()
	var node: Variant = (entry[0] as Callable).call(info)
	if node is Node3D:
		return node
	push_warning("%s%s: made no Node3D; the original's drawing used." % [_tag(entry[1]), what])
	if node is Node:
		(node as Node).free()
	return null


## The keys add_camera's `camera` may have, and their types (warned otherwise, PluginHost.warn_spec).
const CAMERA_KEYS := {"id": [TYPE_STRING], "place": [TYPE_CALLABLE], "label": [TYPE_STRING, TYPE_STRING_NAME], "like": [TYPE_INT, TYPE_FLOAT]}


## A plugin camera after the original's four: `camera` has id (String, unique), place (a Callable
## place(frame: Dictionary) -> Transform3D, the camera's pose for that picture; the frame is
## PluginViews.frame's), and may have label (String) and like (the original mode 0-3 it acts as,
## default 2); for plugin `owner`. False, with a warning, without an id or place, or with an id taken.
func add_camera(camera: Dictionary, owner := "") -> bool:
	var id: Variant = camera.get("id")
	if not (id is String) or str(id).is_empty() or not (camera.get("place") is Callable):
		push_warning("%sa camera needs an id (String) and place (Callable); not added." % _tag(owner))
		return false
	for other in cameras:
		if other["id"] == id:
			push_warning("%scamera %s is already added by %s; not added." % [_tag(owner), id, other["owner"]])
			return false
	PluginHost.warn_spec(camera, CAMERA_KEYS, "camera %s" % id, PluginHost.owner_or(owner))
	var entry := camera.duplicate()
	entry["like"] = clampi(int(camera.get("like", 2)), 0, CameraRig.MODES - 1)
	entry["label"] = str(camera.get("label", id))
	entry["owner"] = PluginHost.owner_or(owner)
	cameras.append(entry)
	return true


## The races' views put in the window by `make` (see the header; Callable() none again), for plugin
## `owner`. False, with a warning, while another plugin has it.
func set_race_container(make: Callable, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	if not race_container.is_empty() and race_container["owner"] != owner:
		push_warning("%sthe race container is %s's already; not taken." % [_tag(owner), race_container["owner"]])
		return false
	race_container = {} if not make.is_valid() else {"make": make, "owner": owner}
	return true


## What race view `view` goes into the window as: the race container's Control, null for the view
## itself (no container, or it leaves this race alone; a wrong result warns and is left out).
func contain_race(view: TrackView) -> Control:
	if race_container.is_empty():
		return null
	var made: Variant = race_container["make"].call(view)
	if made == null or made is Control:
		return made
	push_warning("%sthe race container gave no Control; the race alone in the window." % _tag(str(race_container["owner"])))
	return null


## A post-process pass `id` drawing `material` (a ShaderMaterial of a canvas_item shader that reads
## hint_screen_texture) over the picture at `order` (lower first; equal ones in the order added), for
## plugin `owner`, where `scope` says (SCOPE_BOTH, SCOPE_RACE or SCOPE_MENUS; another warns and is
## both); an id already there is replaced.
func add_pass(id: String, material: Material, order := 0, owner := "", scope := SCOPE_BOTH) -> void:
	if not scope in SCOPES:
		push_warning("%spass %s: no scope \"%s\" (race, menus or both); both used." % [_tag(owner), id, scope])
		scope = SCOPE_BOTH
	remove_pass(id)
	passes.append({"id": id, "material": material, "order": order, "owner": PluginHost.owner_or(owner), "seq": _seq, "scope": scope})
	_seq += 1
	passes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["order"] < b["order"] or (a["order"] == b["order"] and a["seq"] < b["seq"]))
	_build_post()


## Pass `id` runs where `scope` says from now on; false when there is no such pass or scope.
func set_pass_scope(id: String, scope: String) -> bool:
	if not scope in SCOPES:
		return false
	for p in passes:
		if p["id"] == id:
			p["scope"] = scope
			if _post_layer != null:
				(_post_layer as PostLayer).update()
			return true
	return false


func remove_pass(id: String) -> void:
	var before := passes.size()
	passes = passes.filter(func(p: Dictionary) -> bool: return p["id"] != id)
	if passes.size() != before:
		_build_post()


## Game: the passes go over `parent`'s picture (made now and whenever they change; none, no layer);
## `race_shown` () -> bool says whether a race's picture is on screen (the passes' scope).
func attach_post(parent: Node, race_shown := Callable()) -> void:
	_post_parent = parent
	_race_shown = race_shown
	_build_post()


## Where the original's 320x200 picture lies in a window of `size`: its middle 4:3, the full height
## (window_scale: vh / 240 across, vh / 200 down), as MenuScreen and the Hud place it.
static func original_rect(size: Vector2) -> Rect2:
	var px := Vector2(size.y / 240.0, size.y / 200.0)
	var w := 320.0 * px.x
	return Rect2((size.x - w) / 2.0, 0.0, w, 200.0 * px.y)


func _build_post() -> void:
	if _post_parent == null:
		return
	if _post_layer != null:
		_post_layer.queue_free()
		_post_layer = null
	if passes.is_empty():
		return
	var layer := PostLayer.new()
	layer.layer = POST_LAYER
	layer.registry = self
	for p in passes:
		var copy := BackBufferCopy.new()
		copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		layer.add_child(copy)
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.material = p["material"]
		layer.add_child(rect)
		layer.nodes.append([copy, rect, p])
	_post_layer = layer
	_post_parent.add_child(layer)
	layer.update()


## The post-process passes' layer: each frame their scope (shown or not) and the screen's uniforms.
class PostLayer extends CanvasLayer:
	var registry: ViewRegistry
	## [BackBufferCopy, ColorRect, the pass] per pass.
	var nodes: Array = []
	var _size := Vector2.ZERO

	func _process(_delta: float) -> void:
		update()

	func update() -> void:
		if not is_inside_tree():
			return
		var size := get_viewport().get_visible_rect().size
		var race := registry._race_shown.is_valid() and bool(registry._race_shown.call())
		var resized := size != _size
		_size = size
		var rect := ViewRegistry.original_rect(size)
		for n: Array in nodes:
			var p: Dictionary = n[2]
			var on: bool = p["scope"] == ViewRegistry.SCOPE_BOTH or (p["scope"] == ViewRegistry.SCOPE_RACE) == race
			(n[0] as CanvasItem).visible = on
			(n[1] as CanvasItem).visible = on
			var mat := p["material"] as ShaderMaterial
			if mat != null and resized:
				mat.set_shader_parameter("original_size", Vector2(320.0, 200.0))
				mat.set_shader_parameter("window_scale", Vector2(size.y / 240.0, size.y / 200.0))
				mat.set_shader_parameter("original_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))


static func _tag(owner: String) -> String:
	return "[%s] " % owner if owner != "" else ""
