class_name ViewRegistry
extends RefCounted
## What the race's picture is made of, as tables plugins add to (Game.views);
## nothing here reaches the simulation. docs/plugins/views.md has the API.

## CanvasLayer of the post-process passes, over everything the game draws.
const POST_LAYER := 100
## A post-process pass's scope (add_pass): where it runs.
const SCOPE_BOTH := "both"
const SCOPE_RACE := "race"
const SCOPE_MENUS := "menus"
const SCOPES := [SCOPE_BOTH, SCOPE_RACE, SCOPE_MENUS]
## Render layers (1 to 20) of the race's drawings; cameras see them all but
## LAYER_WARM_UP, and plugin nodes stay on layer 1.
const LAYER_TRACK := 2
## Car 0's drawing with its wheels and lines; car 1 is on the next layer.
const LAYER_CAR := 3
## Crash pieces and the start truck.
const LAYER_MOVING := 5
## Car copies and plugins' samples that a race view draws once as it loads
## (ShaderWarmUp).
const LAYER_WARM_UP := 19
## The view number (STAGE_SEAT) the car menu's car takes the shading stage
## with; a race's views are 0 and 1 (TrackView.seat).
const MENU_VIEW := 2
## A camera that sees this layer but not layer 1 makes the drawings write
## the shading stage's depth colour (set_shading).
const LAYER_DEPTH := 20


## `layer` (1 to 20) as a cull mask or `layers` bit.
static func layer_bit(layer: int) -> int:
	return 1 << (layer - 1)


## `node` and every VisualInstance3D below it on `layer` alone.
static func put_on_layer(node: Node, layer: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layer_bit(layer)
	for child in node.get_children():
		put_on_layer(child, layer)


## Game's registry, for the menus' renderers; null on the direct way to a race.
static var current: ViewRegistry
## The entries: name -> its class, what its Callable gets, what it is;
## race_view: the first argument is the race view, indexed: an index follows.
const ENTRIES := {
	"sky_view": {"base": "SkyView", "race_view": true, "args": "view: RaceViewApi", "doc": "The horizon and the clouds (the original's skybox_op)."},
	"hud": {"base": "Hud", "race_view": true, "args": "view: RaceViewApi", "doc": "The race's 2D overlay: the dashboard picture, the timer, texts, windscreen cracks, sinking water, and explosions."},
	"dashboard": {"base": "Dashboard", "args": "car_dir: String, car_id: String, car: CarData", "doc": "The cockpit's dashboard picture, and the rows of the 3D view that it leaves open. `make` may return null for no dashboard. views.set_dashboard_base makes the game's dashboard a subclass of the plugin's."},
	"track_scenery": {"base": "TrackScenery", "race_view": true, "args": "view: RaceViewApi", "doc": "The track's shapes placed in the scene: the whole track drawing."},
	"car_view": {"base": "CarView", "race_view": true, "indexed": true, "args": "view: RaceViewApi, index: int", "doc": "A race car's drawing (`index` 0 the player, 1 the opponent), placed at its interpolated pose each frame."},
	"debris_view": {"base": "DebrisView", "race_view": true, "args": "view: RaceViewApi", "doc": "The pieces of a crashed car or a hit sign."},
	"track_mesh": {"base": "TrackMesh", "args": "data: StuntsData", "doc": "The track shapes' meshes and materials."},
	"shape_mesh": {"base": "ShapeMesh", "args": "data: StuntsData", "doc": "The meshes and materials of the cars and the crash pieces, and the colours."},
	"lighting": {"base": "RaceLighting", "race_view": true, "args": "view: RaceViewApi", "doc": "The 3D scene's environment, lights, and the default drawings' materials."},
}
const _NONE := []

## name -> the Callable making it now.
var _entries := {}
## name -> the game's own Callable.
var _defaults := {}
## name -> the plugin that replaced it last ("" the game).
var _owners := {}
## name -> [[make, owner], ...], each replacement wrapping the one before.
var _layers := {}
## id -> [[make, owner], ...]: the last is drawn, an earlier one returns when
## the last one's plugin is switched off.
var _element_models := {}
var _terrain_models := {}
## TrackRegistry.key -> [[make, owner], ...].
var _piece_models := {}
## The plugin cameras: {id, label, like, place, owner, replaces (-1 none),
## replays, dashboard (only for a camera with its own dashboard switch)}.
var cameras: Array[Dictionary] = []
## set_race_container's {make, owner}, {} without.
var race_container := {}
## set_shading's {code, ground, material, owner}, {} without.
var shading := {}
## set_track_surface's {code, ground, sky, owner}, {} without.
var track_surface := {}
## set_dashboard_base's {make, owner}, {} without.
var dashboard_base := {}
## set_dashboard_place's {make, owner}, {} without.
var dashboard_place := {}
## A race view applies the new stage to its drawings at once.
signal shading_changed
## The plugins' shader globals: id -> owner.
var shader_globals := {}
## hash(bytes) -> [[bytes, image, owner, prepared: Image, false or null], ...]
var _pictures := {}
## The post-process passes, sorted: {id, material, order, owner, seq, scope}.
var passes: Array[Dictionary] = []
var _seq := 0
var _post_parent: Node
var _post_layer: CanvasLayer
## Game's Callable() -> bool: whether a race's picture is on screen.
var _race_shown := Callable()


func _init() -> void:
	_defaults = {
		"sky_view": func(view: TrackView) -> SkyView: return SkyView.new(view),
		"hud": func(view: TrackView) -> Hud: return Hud.new(view),
		"dashboard": func(car_dir: String, car_id: String, car: CarData) -> Dashboard: return Dashboard.load_for(car_dir, car_id, car, _blank_dashboard()),
		"track_scenery": func(view: TrackView) -> TrackScenery: return TrackScenery.new(view),
		"car_view": func(_view: TrackView, _index: int) -> CarView: return CarView.new(),
		"debris_view": func(_view: TrackView) -> DebrisView: return DebrisView.new(),
		"track_mesh": func(data: StuntsData) -> TrackMesh: return TrackMesh.new(data),
		"shape_mesh": func(data: StuntsData) -> ShapeMesh: return ShapeMesh.new(data),
		"lighting": func(_view: TrackView) -> RaceLighting: return RaceLighting.new(),
	}
	_entries = _defaults.duplicate()


## `make` gets the entry's arguments, then the Callable it replaces; an
## owner's second call replaces its own, and Callable() takes it out.
func replace(entry: String, make: Callable, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	if not ENTRIES.has(entry):
		push_warning("%sno view entry named \"%s\"; not replaced." % [PluginHost.tag(owner), entry])
		return false
	var own := func(layer: Array) -> bool: return layer[1] == owner
	_layers[entry] = _set_own(_layers.get(entry, []), [make, owner] if make.is_valid() else [], own)
	_rebuild(entry)
	return true


## `list` with the first item that `is_own` picks replaced by `item` in
## place, or taken out for []; `item` goes at the end when none is picked.
static func _set_own(list: Array, item: Array, is_own: Callable) -> Array:
	var at := -1
	for i in list.size():
		if is_own.call(list[i]):
			at = i
			break
	if item.is_empty():
		if at >= 0:
			list.remove_at(at)
	elif at >= 0:
		list[at] = item
	else:
		list.append(item)
	return list


func _rebuild(entry: String) -> void:
	var fn: Callable = _defaults[entry]
	var layers: Array = _layers.get(entry, _NONE)
	for layer: Array in layers:
		fn = PluginHost.owned(layer[1], layer[0]).bind(fn)
	_entries[entry] = fn
	if layers.is_empty():
		_owners.erase(entry)
		_layers.erase(entry)
	else:
		_owners[entry] = layers[-1][1]


## Entries are rebuilt from the game's own with the other plugins' wraps.
func remove_owner(owner: String) -> void:
	remove_shading(owner)
	remove_track_surface(owner)
	for global_id: String in shader_globals.keys():
		if shader_globals[global_id] == owner:
			remove_shader_global(global_id)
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
	if dashboard_base.get("owner", "") == owner:
		dashboard_base = {}
	if dashboard_place.get("owner", "") == owner:
		dashboard_place = {}
	var before := passes.size()
	passes = passes.filter(func(p: Dictionary) -> bool: return p["owner"] != owner)
	if passes.size() != before:
		_build_post()


## A renderer for the menus' 3D: Game's registry's, the game's own without it.
static func renderer(entry: String, data: StuntsData) -> Object:
	if current != null:
		return current.make(entry, [data])
	return ShapeMesh.new(data) if entry == "shape_mesh" else TrackMesh.new(data)


func replaced(entry: String) -> bool:
	return _owners.has(entry)


## The game's own object when a replacement's is not of the entry's class (a
## dashboard may be null).
func make(entry: String, args := []) -> Object:
	var obj: Variant = (_entries[entry] as Callable).callv(args)
	if not _owners.has(entry) or _fits(entry, obj):
		return obj
	push_warning("%sview entry %s: made %s, not a %s; the game's own used." % [PluginHost.tag(_owners[entry]), entry, type_string(typeof(obj)) if not (obj is Object) else (obj as Object).get_class(), ENTRIES[entry]["base"]])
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


## Keyed by the original's chunk bytes, so another plugin's replacement keeps
## its own look; an owner's second call replaces its own, null takes it out.
func set_picture(original: PackedByteArray, image: Image, owner := "") -> void:
	owner = PluginHost.owner_or(owner)
	var key := hash(original)
	var own := func(entry: Array) -> bool: return entry[2] == owner and entry[0] == original
	var list := _set_own(_pictures.get(key, []), [original, image, owner, null] if image != null else [], own)
	if list.is_empty():
		_pictures.erase(key)
	else:
		_pictures[key] = list


## RGBA8, alpha 0 where the shape is transparent; null when none is set.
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


## True when `image` is a whole multiple of the shape's size.
static func picture_fits(image: Image, sprite: StuntsSprite) -> bool:
	var k := image.get_width() / sprite.width if image != null and sprite.width > 0 else 0
	return k >= 1 and image.get_width() == sprite.width * k and image.get_height() == sprite.height * k


## False when `image` is not a whole multiple of the shape's size.
static func _prepare(image: Image, sprite: StuntsSprite, owner: String) -> Variant:
	if not picture_fits(image, sprite):
		push_warning("%sa picture for a %dx%d shape must be a whole number of times its size; left out." % [PluginHost.tag(owner), sprite.width, sprite.height])
		return false
	var k := image.get_width() / sprite.width
	var w := sprite.width * k
	var h := sprite.height * k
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


func set_element_model(id: int, make: Callable, owner := "") -> void:
	_push(_element_models, id, make, owner)


func set_terrain_model(id: int, make: Callable, owner := "") -> void:
	_push(_terrain_models, id, make, owner)


func set_piece_model(piece_key: String, make: Callable, owner := "") -> void:
	_push(_piece_models, piece_key, make, owner)


## An owner's second model for `key` replaces its own; Callable() takes it out.
func _push(table: Dictionary, key: Variant, make: Callable, owner: String) -> void:
	owner = PluginHost.owner_or(owner)
	var own := func(entry: Array) -> bool: return entry[1] == owner
	var list := _set_own(table.get(key, []), [make, owner] if make.is_valid() else [], own)
	if list.is_empty():
		table.erase(key)
	else:
		table[key] = list


## The model drawn, [make, owner]; [] for none.
static func _top(table: Dictionary, key: Variant) -> Array:
	var list: Array = table.get(key, _NONE)
	return list[-1] if not list.is_empty() else _NONE


## For a renderer to wrap; an empty Callable for none.
func piece_model_of(piece_key: String) -> Callable:
	var entry: Array = _top(_piece_models, piece_key)
	return PluginHost.owned(entry[1], entry[0]) if not entry.is_empty() else Callable()


func has_models() -> bool:
	return not _element_models.is_empty() or not _terrain_models.is_empty() or not _piece_models.is_empty()


## Null when no plugin has one: the original's drawing then.
func model(terrain: bool, id: int, info: Dictionary) -> Node3D:
	var entry: Array = _top(_terrain_models if terrain else _element_models, id)
	return _make(entry, info, "%s model %d" % ["terrain" if terrain else "element", id])


## Null when the piece has none: its stand-in's drawing then.
func piece_model(piece_key: String, info: Dictionary) -> Node3D:
	return _make(_top(_piece_models, piece_key), info, "track piece %s" % piece_key)


func _make(entry: Array, info: Dictionary, what: String) -> Node3D:
	if entry.is_empty() or not (entry[0] as Callable).is_valid():
		return null
	info.make_read_only()
	var node: Variant = PluginHost.call_as(entry[1], entry[0], [info])
	if node is Node3D:
		return node
	push_warning("%s%s: made no Node3D; the original's drawing used." % [PluginHost.tag(entry[1]), what])
	if node is Node:
		(node as Node).free()
	return null


## add_camera's keys and their types (PluginHost.warn_spec warns otherwise).
const CAMERA_KEYS := {"id": [TYPE_STRING], "place": [TYPE_CALLABLE], "label": [TYPE_STRING, TYPE_STRING_NAME], "like": [TYPE_INT, TYPE_FLOAT],
	"replaces": [TYPE_INT, TYPE_FLOAT], "replays": [TYPE_BOOL], "dashboard": [TYPE_BOOL]}


## False, with a warning, without id or place, or with a taken id.
func add_camera(camera: Dictionary, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	var id: Variant = camera.get("id")
	if not (id is String) or str(id).is_empty() or not (camera.get("place") is Callable):
		push_warning("%sa camera needs an id (String) and place (Callable); not added." % PluginHost.tag(owner))
		return false
	for other in cameras:
		if other["id"] == id:
			push_warning("%scamera %s is already added by %s; not added." % [PluginHost.tag(owner), id, other["owner"]])
			return false
	PluginHost.warn_spec(camera, CAMERA_KEYS, "camera %s" % id, owner)
	var entry := camera.duplicate()
	var replaces: Variant = camera.get("replaces", -1)
	entry["replaces"] = int(replaces) if (replaces is int or replaces is float) else -1
	if entry["replaces"] >= CameraRig.MODES or entry["replaces"] < -1:
		push_warning("%scamera %s: replaces is 0 to 3; it replaces none." % [PluginHost.tag(owner), id])
		entry["replaces"] = -1
	var like: Variant = camera.get("like", entry["replaces"] if entry["replaces"] >= 0 else 2)
	entry["like"] = clampi(int(like) if (like is int or like is float) else 2, 0, CameraRig.MODES - 1)
	entry["replays"] = camera.get("replays", true) != false
	if not (camera.get("dashboard") is bool):
		entry.erase("dashboard")  # it shares the original modes' switch
	entry["label"] = str(camera.get("label", id))
	entry["owner"] = owner
	cameras.append(entry)
	return true


## Callable() lets it go; false, with a warning, while another plugin has it.
func set_race_container(make: Callable, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	if not race_container.is_empty() and race_container["owner"] != owner:
		push_warning("%sthe race container is %s's already; not taken." % [PluginHost.tag(owner), race_container["owner"]])
		return false
	race_container = {} if not make.is_valid() else {"make": make, "owner": owner}
	return true


## The race drawings' shading stage: `code`, GLSL, with `ground` and `material`
## as docs/plugins/views.md says. False for a bad stage or a taken place.
func set_shading(stage: Dictionary, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	if not shading.is_empty() and shading["owner"] != owner:
		push_warning("%sthe shading stage is %s's already; not taken." % [PluginHost.tag(owner), shading["owner"]])
		return false
	if not stage.get("code") is String or not stage.get("ground", false) is bool or not stage.get("material", false) is bool:
		push_warning("%sa shading stage needs code (a String), ground and material (bools); not set." % PluginHost.tag(owner))
		return false
	shading = {"code": stage["code"], "ground": stage.get("ground", false), "material": stage.get("material", false), "owner": owner}
	shading_changed.emit()
	return true


## Takes `owner`'s stage out of the drawings at once.
func remove_shading(owner: String) -> void:
	if shading.get("owner", "") == owner:
		shading = {}
		shading_changed.emit()


## The track's surface step (docs/plugins/views.md): `code`, GLSL with
## surface_shade, `ground`, and `sky`, GLSL with sky_shade.
func set_track_surface(surface: Dictionary, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	if not track_surface.is_empty() and track_surface["owner"] != owner:
		push_warning("%sthe track surface is %s's already; not taken." % [PluginHost.tag(owner), track_surface["owner"]])
		return false
	var problem := surface_problem(surface)
	if not problem.is_empty():
		push_warning("%s%s; not set." % [PluginHost.tag(owner), problem])
		return false
	var taken := {"code": surface.get("code", ""), "ground": surface.get("ground", false), "sky": surface.get("sky", ""), "owner": owner}
	# the same surface again would only rebuild the sky's shaders
	if taken == track_surface:
		return true
	track_surface = taken
	shading_changed.emit()
	return true


## What is wrong with `surface` as a track surface, "" when nothing is.
static func surface_problem(surface: Dictionary) -> String:
	var code: Variant = surface.get("code", "")
	var ground: Variant = surface.get("ground", false)
	var sky: Variant = surface.get("sky", "")
	if not code is String or not ground is bool or not sky is String:
		return "a track surface's code and sky are Strings and its ground a bool"
	if code.is_empty() and sky.is_empty():
		return "a track surface needs code or sky"
	if code.is_empty() and ground:
		return "a track surface with ground needs code"
	return ""


## Takes `owner`'s surface out of the track at once.
func remove_track_surface(owner: String) -> void:
	if track_surface.get("owner", "") == owner:
		track_surface = {}
		shading_changed.emit()


## `make`() -> a Dashboard subclass the dashboard entry fills; Callable() lets
## it go. False, with a warning, while another plugin has it.
func set_dashboard_base(make: Callable, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	if not dashboard_base.is_empty() and dashboard_base["owner"] != owner:
		push_warning("%sthe dashboard base is %s's already; not taken." % [PluginHost.tag(owner), dashboard_base["owner"]])
		return false
	dashboard_base = {} if not make.is_valid() else {"make": make, "owner": owner}
	return true


## The Dashboard that the game's entry fills: the plugin's base, else null.
func _blank_dashboard() -> Dashboard:
	if dashboard_base.is_empty():
		return null
	var made: Variant = PluginHost.call_as(dashboard_base["owner"], dashboard_base["make"])
	if made is Dashboard:
		return made
	push_warning("%sthe dashboard base made no Dashboard; the game's own used." % PluginHost.tag(str(dashboard_base["owner"])))
	return null


## `make`(view_size) -> Rect2 places the dashboard picture; Callable() lets
## it go. False, with a warning, while another plugin has it.
func set_dashboard_place(make: Callable, owner := "") -> bool:
	owner = PluginHost.owner_or(owner)
	if not dashboard_place.is_empty() and dashboard_place["owner"] != owner:
		push_warning("%sthe dashboard place is %s's already; not taken." % [PluginHost.tag(owner), dashboard_place["owner"]])
		return false
	dashboard_place = {} if not make.is_valid() else {"make": make, "owner": owner}
	return true


## The dashboard picture's rectangle in a view of `size`: the plugin's place,
## else the original's 320x200 centred; a place that is no Rect2 is let go.
func dashboard_rect(size: Vector2) -> Rect2:
	if dashboard_place.is_empty():
		return original_rect(size)
	var owner: String = dashboard_place["owner"]
	var made: Variant = PluginHost.call_as(owner, dashboard_place["make"], [size])
	if made is Rect2:
		return made
	push_warning("%sthe dashboard place gave no Rect2; let go." % PluginHost.tag(owner))
	dashboard_place = {}
	return original_rect(size)


## The container's Control for `view`, null to put the view in the window alone.
func contain_race(view: TrackView) -> Control:
	if race_container.is_empty():
		return null
	var made: Variant = PluginHost.call_as(race_container["owner"], race_container["make"], [view])
	if made == null or made is Control:
		return made
	push_warning("%sthe race container gave no Control; the race alone in the window." % PluginHost.tag(str(race_container["owner"])))
	return null


## Lower order first, equal ones in the order added; an unknown scope warns and
## is SCOPE_BOTH. An id already there is replaced.
func add_pass(id: String, material: Material, order := 0, owner := "", scope := SCOPE_BOTH) -> void:
	if not scope in SCOPES:
		push_warning("%spass %s: no scope \"%s\" (race, menus or both); both used." % [PluginHost.tag(owner), id, scope])
		scope = SCOPE_BOTH
	remove_pass(id)
	passes.append({"id": id, "material": material, "order": order, "owner": PluginHost.owner_or(owner), "seq": _seq, "scope": scope})
	_seq += 1
	passes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["order"] < b["order"] or (a["order"] == b["order"] and a["seq"] < b["seq"]))
	_build_post()


func remove_pass(id: String) -> void:
	var before := passes.size()
	passes = passes.filter(func(p: Dictionary) -> bool: return p["id"] != id)
	if passes.size() != before:
		_build_post()


## False, with no change, for an id that a plugin or the project has.
func add_shader_global(global_id: String, type: RenderingServer.GlobalShaderParameterType, value: Variant, owner := "") -> bool:
	if has_shader_global(global_id):
		return false
	RenderingServer.global_shader_parameter_add(global_id, type, value)
	shader_globals[global_id] = PluginHost.owner_or(owner)
	return true


## True when a plugin added `global_id`, or the project declares it.
func has_shader_global(global_id: String) -> bool:
	return shader_globals.has(global_id) or ProjectSettings.has_setting("shader_globals/" + global_id)


func remove_shader_global(global_id: String) -> void:
	if shader_globals.erase(global_id):
		RenderingServer.global_shader_parameter_remove(global_id)


## The layer is rebuilt whenever the passes change; no passes, no layer.
func attach_post(parent: Node, race_shown := Callable()) -> void:
	_post_parent = parent
	_race_shown = race_shown
	_build_post()


## The size of the original's picture, in its pixels.
const WIDTH := 320
const HEIGHT := 200


## A 320x200 pixel stretched to 4:3: vh / 240 wide and vh / 200 tall.
static func original_pixel(size: Vector2) -> Vector2:
	return Vector2(size.y / 240.0, size.y / 200.0)


## The original's 320x200 picture: the middle 4:3 at full height, vh / 240
## across and vh / 200 down, as MenuScreen and the Hud place it.
static func original_rect(size: Vector2) -> Rect2:
	var px := original_pixel(size)
	var w := WIDTH * px.x
	return Rect2((size.x - w) / 2.0, 0.0, w, HEIGHT * px.y)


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


## Each frame shows passes by scope; the uniforms are set when the size changes.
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
				mat.set_shader_parameter("window_scale", ViewRegistry.original_pixel(size))
				mat.set_shader_parameter("original_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
