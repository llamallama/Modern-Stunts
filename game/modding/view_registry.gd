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
## tiles east, bit 0 two rows).
## Cameras (add_camera): plugin cameras after the original's four, which the camera key (C) and the
## replay panel's camera button go through: 0, 1, 2, 3, then the plugin cameras in the order added,
## then 0 again. A plugin camera has a String id (never one of the original's numbered modes) and acts
## as the original's mode `like` (default 2) everywhere the game reads the mode (the sound, the replay
## panel, the cockpit's car hiding, the idle demo's next mode), so nothing kept or recorded ever holds
## a plugin camera.
## Post-process (add_pass): full-screen passes over the final picture (the race, its overlays and the
## menus), lowest order first: each a ShaderMaterial on a full-screen ColorRect reading the picture so
## far (hint_screen_texture), on CanvasLayer POST_LAYER under Game. No pass: no layer at all.
## Layers of the picture, back to front: the sky (CanvasLayer -1, behind the 3D scene), the 3D scene
## (the track, cars and a plugin's nodes in PluginViews.root, by depth), the race's 2D overlay (Hud,
## CanvasLayer 0), the plugins' overlays (PluginViews.overlay(order), above the Hud, by order), the menus
## and the replay panel (MenuScreen, CanvasLayer 1), then the post-process passes (POST_LAYER).

## CanvasLayer of the post-process passes, over everything the game draws.
const POST_LAYER := 100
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
var _element_models := {}
var _terrain_models := {}
## The plugin cameras: {id, label, like, place, owner}.
var cameras: Array[Dictionary] = []
## The post-process passes, sorted: {id, material, order, owner, seq}.
var passes: Array[Dictionary] = []
var _seq := 0
var _post_parent: Node
var _post_layer: CanvasLayer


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
	_entries[entry] = make.bind(_entries[entry])
	_owners[entry] = owner
	return true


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


## Track element `id`'s drawing made by `make(info) -> Node3D` (see the header), for plugin `owner`.
func set_element_model(id: int, make: Callable, owner := "") -> void:
	_element_models[id] = [make, owner]


## Terrain `id`'s drawing made by `make(info) -> Node3D`, for plugin `owner`.
func set_terrain_model(id: int, make: Callable, owner := "") -> void:
	_terrain_models[id] = [make, owner]


func has_models() -> bool:
	return not _element_models.is_empty() or not _terrain_models.is_empty()


## The plugin's node for element (`terrain` false) or terrain `id` at `info`, null when it has none
## (the original's drawing then).
func model(terrain: bool, id: int, info: Dictionary) -> Node3D:
	var entry: Array = (_terrain_models if terrain else _element_models).get(id, _NONE)
	if entry.is_empty():
		return null
	info.make_read_only()
	var node: Variant = (entry[0] as Callable).call(info)
	if node is Node3D:
		return node
	push_warning("%s%s model %d: made no Node3D; the original's drawing used." % [_tag(entry[1]), "terrain" if terrain else "element", id])
	if node is Node:
		(node as Node).free()
	return null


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
	var entry := camera.duplicate()
	entry["like"] = clampi(int(camera.get("like", 2)), 0, CameraRig.MODES - 1)
	entry["label"] = str(camera.get("label", id))
	entry["owner"] = owner
	cameras.append(entry)
	return true


## A post-process pass `id` drawing `material` (a ShaderMaterial of a canvas_item shader that reads
## hint_screen_texture) over the picture at `order` (lower first; equal ones in the order added), for
## plugin `owner`; an id already there is replaced.
func add_pass(id: String, material: Material, order := 0, owner := "") -> void:
	remove_pass(id)
	passes.append({"id": id, "material": material, "order": order, "owner": owner, "seq": _seq})
	_seq += 1
	passes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["order"] < b["order"] or (a["order"] == b["order"] and a["seq"] < b["seq"]))
	_build_post()


func remove_pass(id: String) -> void:
	var before := passes.size()
	passes = passes.filter(func(p: Dictionary) -> bool: return p["id"] != id)
	if passes.size() != before:
		_build_post()


## Game: the passes go over `parent`'s picture (made now and whenever they change; none, no layer).
func attach_post(parent: Node) -> void:
	_post_parent = parent
	_build_post()


func _build_post() -> void:
	if _post_parent == null:
		return
	if _post_layer != null:
		_post_layer.queue_free()
		_post_layer = null
	if passes.is_empty():
		return
	_post_layer = CanvasLayer.new()
	_post_layer.layer = POST_LAYER
	for p in passes:
		var copy := BackBufferCopy.new()
		copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		_post_layer.add_child(copy)
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.material = p["material"]
		_post_layer.add_child(rect)
	_post_parent.add_child(_post_layer)


static func _tag(owner: String) -> String:
	return "[%s] " % owner if owner != "" else ""
