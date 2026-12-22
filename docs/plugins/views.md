Covers: game/modding/api/views_api.gd, game/modding/api/race_view_api.gd, game/modding/view_registry.gd, game/view/plugin_views.gd, game/view/frame_root.gd, game/view/shader_warm_up.gd, game/view/drive_camera.gd, game/view/track_scenery.gd (tile_drawings), game/view/race_lighting.gd, game/view/car_view.gd, game/view/drawing_shading.gd, game/view/track_decals.gd, game/view/sky_view.gd (ground shading), game/menu/menu_car.gd (car_menu_frame), game/sim/dashboard.gd (update, wheel_centre), game/view/hud.gd (finish_at_once), game/sim/track_map.gd (path), game/sim/car_sim.gd (path_piece, next_path_piece, arrow, going_back, respawn_tick)

# Views, cameras, and the HUD

This page is the reference for the `views` group and the view hooks. They change only the picture.
The picture is drawn outside the simulation, so nothing here can change a race or a replay. A call
in the `views` group never makes a plugin a race plugin. Its races' times stay in the `.HIG`, and
it writes no replay sidecar.

[`docs/plugin_examples/views/`](../plugin_examples/views/) is a complete plugin. It adds a camera and
a post-process pass.

## How the calls work

The `views` group has two kinds of calls:

| Kind | When to call | What it does |
|---|---|---|
| Table calls | In `_plugin_loaded` or `_menus_ready`, before the first race | Fill the tables that each race reads when it is made: the view entries, models, cameras, passes, pictures, shader globals, the race container, the dashboard, and the shading |
| Node calls | With a frame that a view hook passed | Put your nodes in that view. The view frees them when it goes |

These rules hold for every call:

- A refused call logs a warning and returns false.
- A plugin's second call for the same entry, model, picture, or place replaces its own first call.
- A camera id or a pass id can be added once. A second `add_camera` or `add_pass` with a taken id is
  refused, even when the plugin itself took it.
- Switching the plugin off undoes all of its calls.
- The game runs each entry's `make`, model `make`, camera `place`, and race container `make` as the
  code of the plugin that set it. So what such a callable makes belongs to that plugin
  ([lifecycle.md](lifecycle.md)).

## Calls

| Call | Feature | Section |
|---|---|---|
| `set_view_entry(entry_name, make)` | `views`, `renderers`, `lighting` | [View entries](#view-entries) |
| `set_dashboard_base(make)` | `dashboard_base` | [The dashboard](#the-dashboard) |
| `set_dashboard_place(make)` | `dashboard_place` | [The dashboard](#the-dashboard) |
| `set_element_model(element_id, make)` | `renderers` | [Models per track element or terrain](#models-per-track-element-or-terrain) |
| `set_terrain_model(terrain_id, make)` | `renderers` | [Models per track element or terrain](#models-per-track-element-or-terrain) |
| `add_camera(camera_id, spec)` | `cameras` | [Plugin cameras](#plugin-cameras) |
| `add_pass(pass_id, material, order := 0, scope := "both")` | `post_process` | [Post-process passes](#post-process-passes) |
| `remove_pass(pass_id)` | `post_process` | [Post-process passes](#post-process-passes) |
| `set_picture(original, image)` | `pictures` | [Sharper pictures](#sharper-pictures) |
| `add_overlay(frame, node, order := 0)` | `race_frame` | [Adding nodes](#adding-nodes) |
| `add_node(frame, node)` | `race_frame` | [Adding nodes](#adding-nodes) |
| `warm_up(frame, node)` | `warm_up` | [Warming up shaders](#warming-up-shaders) |
| `set_shading(stage)` | `drawing_shading` | [Shading the race's drawings](#shading-the-races-drawings) |
| `set_track_surface(surface)` | `track_surface` | [The track's surface](#the-tracks-surface) |
| `add_shader_global(global_id, type, value)` | `drawing_shading` | [Shader globals](#shader-globals) |
| `set_shader_global(global_id, value)` | `drawing_shading` | [Shader globals](#shader-globals) |
| `remove_shader_global(global_id)` | `drawing_shading` | [Shader globals](#shader-globals) |
| `add_track_decals(frame, decal_id, decals)` | `track_decals` | [Decals on the track](#decals-on-the-track) |
| `remove_track_decals(frame, decal_id)` | `track_decals` | [Decals on the track](#decals-on-the-track) |
| `set_track_decals_shown(frame, decal_id, shown)` | `track_decals` | [Decals on the track](#decals-on-the-track) |
| `set_race_container(make)` | `race_container` | [Race containers and seat views](#race-containers-and-seat-views) |

## Layers of the picture

From back to front, the picture has these layers:

| Order | Layer | What it holds |
|---|---|---|
| 1 | CanvasLayer -1 | The sky, behind the 3D scene |
| 2 | The 3D scene | The track, the cars, and the plugin nodes, sorted by depth. When a shading stage or a track surface sets `ground`, it also holds [the sky's ground](#the-skys-ground), behind every drawing |
| 3 | CanvasLayer 0 | The race's HUD |
| 4 | CanvasLayer 0, after the HUD | The plugin overlays, sorted by order |
| 5 | CanvasLayer 1 | The menus and the replay panel |
| 6 | CanvasLayer 100 | The post-process passes |

## View entries

The view entries are the objects that make the race's picture: `sky_view`, `hud`, `dashboard`,
`track_scenery`, `car_view`, `debris_view`, `track_mesh`, `shape_mesh`, and `lighting`.
[view-entries.md](view-entries.md) lists each entry's base class and arguments.

### Replacing or wrapping an entry

`views.set_view_entry(entry_name, make)` puts `make` in the entry's place:

- `make` gets the entry's arguments, then `below`. `below` is the Callable that `make` replaces, and
  it takes the same arguments.
- `make` can return an object of its own. It can also call `below` and change the result.
- The result must be the entry's base class or a subclass of it. For anything else, the game logs a
  warning and uses its own object.
- Only `dashboard` may return null, for no dashboard.
- `Callable()` takes the plugin's entry out.
- An unknown entry name is refused.

An entry whose first argument is the race's view gets a [`RaceViewApi`](#raceviewapi). This wrap
is from `game/plugins/split_screen/main.gd`:

```gdscript
views.set_view_entry("hud", func(view: RaceViewApi, base: Callable) -> Hud:
	var hud: Hud = base.call(view)
	hud.finish_at_once = view.human_opponent()
	return hud)
```

Several plugins can set the same entry. Each one wraps the entries set before it. When a plugin is
switched off, the entry is built again from the game's own, with the other plugins' wraps.

### The lighting entry

`lighting` makes a `RaceLighting`. A subclass can override these methods:

| Method | What it does |
|---|---|
| `environment(sky: Color) -> Environment` | Returns the race's Environment. `sky` is the sky colour |
| `own_sky() -> bool` | Return true to leave out the original's horizon and clouds |
| `finish(root: Node3D, world_env: WorldEnvironment)` | Runs once the race's scene under `root` is built. Add lights here |

The game's drawings are unshaded, so your lights reach only your own materials. To light the cars,
the crash pieces, the start truck, and the clouds, give them materials with
`RaceLighting.each_mesh(root, fn)`. The meshes change while the race runs, so only
`material_overlay` and `material_override` last. Both replace the game's shader. On a track shape,
such as a cloud, that drops `TrackMesh`'s culling of sectors, one-sided faces, and z-bias children.

`each_mesh` doesn't reach the track. The game draws the track in batches, many drawings to a node.
To change the track's colours, use a shading stage
([Shading the race's drawings](#shading-the-races-drawings)).

### The car_view entry

`car_view` makes a `CarView`, one per car. Your class calls `super.setup(...)`. That call sets
`shape` and `node`. `node` is the MeshInstance3D that the race places and hides. After the call, you
can clear `node.mesh` and add your own model under `node`. `update_wheels(sim, camera)` runs for each
picture.

### The track_mesh and shape_mesh entries

`track_mesh` and `shape_mesh` are the two renderers. They also draw the 3D in the menus: the car
menu's car, the track menu's preview, and the intro. To change one, replace the whole entry with a
class of your own. To change only the colours, use a shading stage
([Shading the race's drawings](#shading-the-races-drawings)).

### The hud entry

`hud` makes a `Hud`. Set its `finish_at_once` to true to stop the view's timer when its own car
finishes. The original stops the timer only when the race is over. `game/plugins/split_screen/` sets
it for a second player's race.

### The dashboard

`views.set_dashboard_base(make)` makes the game build the dashboard as a subclass of `Dashboard`:

- `make()` returns a new instance. The game fills it with the car's pictures.
- The subclass may override `update(steering, speed, rpm, knob, changing_gear, gear_timer) -> bool`.
  It composes the picture each frame and returns true when the picture changed.
- Its `car` is the car's `CarData`.
- If `make` returns something that is not a `Dashboard`, the game logs a warning and builds its own.

`game/plugins/boost/` pegs the rev needle this way:

```gdscript
class BoostDash:
	extends Dashboard
	var pegged: Callable

	func update(steering: int, speed: int, rpm: int, knob: Vector2i, changing_gear: bool, gear_timer: int) -> bool:
		if pegged.is_valid() and bool(pegged.call(car)):
			rpm = 0xFFFF
		return super.update(steering, speed, rpm, knob, changing_gear, gear_timer)
```

`views.set_dashboard_place(make)` places the dashboard picture:

- `make(view_size)` returns the picture's Rect2 in the view, for each picture.
- Without it, the picture is the original's 320x200 centred at 4:3 (`ViewRegistry.original_rect`).
- If `make` returns something that is not a Rect2, the game logs a warning and lets the place go.

`game/plugins/wide_dash/` uses it to stretch the dashboard to the window's width.

One plugin holds the dashboard base, and one the dashboard place. While another plugin holds one, the
call is refused. `Callable()` lets go. To wrap the `dashboard` entry instead, use `set_view_entry`.

## Models per track element or terrain

```gdscript
views.set_element_model(0x97, _palm)   # every palm tree
views.set_terrain_model(1, _lake)      # every lake tile
```

`make(info) -> Node3D` draws those tiles in place of the original's drawing:

- Every other id keeps the original's drawing.
- If `make` returns something that is not a Node3D, the game logs a warning and draws the original.
- An id outside the element or terrain table is refused.
- `Callable()` takes the plugin's model out.
- Each plugin keeps one place for each id, from the first time it sets that id. The game draws
  the model in the last place. When its plugin is switched off, the one before it comes back.

The game places and turns the node as it does the original's shape. The scale is `ShapeMesh.SCALE`,
0.01 per original unit, so a tile is 10.24 wide.

`info` is read-only and has these keys:

| Key | Value |
|---|---|
| `id` | The element or terrain id |
| `track_id`, `terrain` | The tile's track byte and terrain byte |
| `col`, `row` | The tile, rows counted from the south |
| `rotation` | In 1/1024 turns, clockwise seen from above |
| `height` | In original units |
| `position` | The node's place in the scene |
| `span` | The element's tile span flag (`TrackObjects.TABLE`) |
| `plugin`, `piece`, `stand_in` | Only on a plugin piece's tiles |

A plugin piece's own model is the `model` key of `race.add_piece`'s spec
([track-pieces.md](track-pieces.md)).

## Plugin cameras

### Adding a camera

From the views example:

```gdscript
views.add_camera("helicopter.camera", {"label": "Helicopter", "place": _place})

func _place(frame: Dictionary) -> Transform3D:
	var car: Transform3D = frame["cars"][frame["followed"]]["transform"]
	var heading := Basis(Vector3.UP, car.basis.get_euler(EULER_ORDER_YXZ).y)
	var eye := car.origin + heading.z * BEHIND + Vector3(0, ABOVE, 0)
	return Transform3D(Basis.looking_at(car.origin - eye, Vector3.UP), eye)
```

`views.add_camera(camera_id, spec)` is refused for an empty or taken id, or for a spec without
`place`. The spec has these keys:

| Key | Feature | Value |
|---|---|---|
| `place` | `cameras` | Required. `Callable(frame) -> Transform3D`: the camera's pose for each picture ([Placing the camera](#placing-the-camera)) |
| `label` | `cameras` | The camera's name. Default: the id |
| `like` | `cameras` | The original mode, 0 to 3, that the game acts on for this camera. Default: `replaces`, else 2 |
| `replaces` | `camera_stand_ins` | An original mode, 0 to 3. The camera takes that mode's place on C, and the mode's F key picks it |
| `replays` | `camera_stand_ins` | False leaves the camera out while a replay or the idle demo plays. Default: true |
| `dashboard` | `camera_stand_ins` | Gives the camera its own dashboard switch, which starts at this value. D changes only that switch while the camera shows. Without this key, the camera uses the original modes' switch |

[view-entries.md](view-entries.md#camera-keys) lists each key's types.

### The camera order

The camera key (C) and the replay panel's camera button go through the cameras in this order:

1. The original's modes 0, 1, 2, and 3. A camera with `replaces` stands in the place of its mode.
   Several cameras that replace the same mode follow each other in the order they were added.
2. The other plugin cameras, in the order they were added.
3. Mode 0 again.

When a replay starts, a view that shows a camera with `replays` false switches to the camera's `like`.
The replaced mode then comes back on C.

`game/plugins/chase_cam/` replaces modes 1, 2, and 3 in drives, each without the dashboard at first.
Its TV camera returns null from `place`, so it shows the original track camera:

```gdscript
views.add_camera("chase_cam.tv", {"label": "TV", "replaces": 3, "replays": false,
	"dashboard": false, "place": _keep_original_pose})
```

### Placing the camera

`place(frame)` returns the camera's pose for each picture:

- Its `frame` is made fresh, with the cars already placed.
- A `place` that returns null keeps the pose of the mode `like`.
- A seat view offers the plugin cameras too. Both views can show one camera at once, so keep any
  state that lasts between pictures per `frame.seat`.

The game keeps the mode `like` while a plugin camera shows. The sound, the replay panel, the
cockpit's car hiding, and the idle demo all read that mode. So nothing that the game keeps or records
ever holds a plugin camera.

### The camera_mode hook

The `camera_mode` filter hook (feature `view_events`) sees each original mode before a view sets it:

```gdscript
func _camera_mode(mode: int, seat: int) -> int
```

`seat` is 0 for the race's view and 1 for a seat view. For a plugin camera, `mode` is its `like`.
Return the mode or another of the four.

### The camera_offset hook

The `camera_offset` filter hook (feature `camera_offset`) runs for each picture of a race view and of
a seat view, after the game places the camera. It gets `{turn, widen}`, the seat, and the picture's
frame. It returns them changed or as they were:

```gdscript
func _camera_offset(offset: Dictionary, seat: int, frame: Dictionary) -> Dictionary:
	var out := offset.duplicate()
	out["turn"] = Vector3(0.0, sin(frame["time"] * 40.0) * 0.004, 0.0)
	out["widen"] = 1.1
	return out
```

| Key | Value |
|---|---|
| `turn` | A Vector3 of Euler angles in radians, turned about the camera's own axes |
| `widen` | 1 for the original's view. The field of view, or the size of the dashboard's frustum, is multiplied by it. It is limited so the field of view stays within Godot's 1 to 179 degrees |

The next picture places the camera again, so nothing builds up. A plugin that returns nothing changed
leaves the original's camera. `game/plugins/boost/` shakes and widens the view this way.

### The camera_changed hook

The `camera_changed` call hook (feature `view_events`) runs when a picture of the race's view has
another mode, plugin camera, followed car, or dashboard than the picture before. It does not run for
the first picture, or for a seat view. Its read-only Dictionary has these keys:

| Key | Value |
|---|---|
| `mode` | The original mode 0 to 3. For a plugin camera, its `like` |
| `plugin_camera` | The plugin camera's id, or "" |
| `followed` | 1 while the cameras follow the other car (key T), else 0 |
| `dashboard` | True when the dashboard shows |
| `from_mode`, `from_plugin_camera`, `from_followed`, `from_dashboard` | The same values for the picture before |

## Post-process passes

```gdscript
var material := ShaderMaterial.new()
material.shader = shader   # a canvas_item shader reading hint_screen_texture
views.add_pass("helicopter.corners", material, 0, "race")
```

`views.add_pass(pass_id, material, order := 0, scope := "both")` adds a full-screen ColorRect with
your material:

- The pass draws over the final picture: the race, the overlays, and the menus.
- The lowest order draws first. Equal orders draw in the order added.
- The call is refused for an empty or taken id, or for an unknown scope.
- `views.remove_pass(pass_id)` takes out one of the plugin's passes.
- With no pass, the game makes no layer at all.
- A pass also covers the overlays. To change only a race view's 3D picture, add a full-screen quad
  through `views.add_node`, with a spatial shader that reads the screen texture. `game/plugins/boost/`
  blurs the road this way, and the dashboard and the HUD stay sharp.

`scope` says when the pass shows:

| Scope | Shows |
|---|---|
| `"both"` (default) | Always |
| `"race"` | While a race's picture is on screen: a drive, the replay panel, or the demo |
| `"menus"` | At all other times |

To change a pass's scope, remove the pass and add it again. It then comes after the others of its
order.

The game sets these uniforms when the window's size changes. Declare the ones that you read:

| Uniform | Value |
|---|---|
| `original_size` | vec2 (320, 200) |
| `window_scale` | vec2: window pixels per original pixel, across and down |
| `original_rect` | vec4: where the 320x200 picture lies in the window, as x, y, width, and height |

## Sharper pictures

`views.set_picture(original, image)` draws a 2D shape of the game files from `image` instead.
Examples are a menu picture or a horizon strip.

The game finds the shape by its chunk's bytes, so pass the original's bytes. Read them with
`game_files.load_res(file_name).chunks[chunk_id]` ([data-and-services.md](data-and-services.md)).

| Rule | Detail |
|---|---|
| Size | The image must be the shape scaled by a whole number, the same across and down |
| Refusal | The call is refused for any other size, and for bytes that are not a picture |
| Colours | The image keeps its own colours |
| Transparency | The image is transparent where the shape is transparent, and opaque everywhere else |
| Taking it out | A null `image` takes the plugin's picture out |

## The race's scene, frames, and nodes

### The race_scene and race_frame hooks

| Hook | Feature | When it runs | What it gets |
|---|---|---|---|
| `race_scene` (call) | `race_frame` | Once, after a race's scene is built | A read-only Dictionary with `root` (the Node3D that holds plugin nodes), `camera` (the race's Camera3D), and `cars` (how many cars race) |
| `race_frame` (call) | `race_frame` | After each picture of the race's view is drawn | The [frame](#the-frame) |

Both dictionaries are frames for the node calls:

```gdscript
var _label: Label

func _race_scene(scene: Dictionary) -> void:
	_label = Label.new()
	views.add_overlay(scene, _label, 5)

func _race_frame(frame: Dictionary) -> void:
	var car: Dictionary = frame["cars"][frame["followed"]]
	_label.text = "%d mph  gear %d" % [int(car["mph"]), car["gear"]]
```

### Adding nodes

| Call | What it does |
|---|---|
| `views.add_overlay(frame, node, order := 0)` | Puts a Control in the frame's view, in the layer of `order`. Each layer is a Control over the view's whole rectangle, above the HUD and below the menus. A lower order lies further back |
| `views.add_node(frame, node)` | Puts a node under the frame's `root`, in the view's 3D world |

Both calls are refused for a dictionary that is not a view's frame, and for a node that is null or
has a parent. The view frees the nodes when it goes, and switch-off frees them too. A plugin may free
them sooner itself.

### Warming up shaders

Godot's Compatibility renderer compiles a shader the first time a picture draws it. An effect that
first shows in the middle of a race makes that picture late. `views.warm_up(frame, node)` does that
compile while the race loads:

1. In `race_scene`, build a node as the effect will draw. Use the same kind of node and the same
   Shader resources. Godot compiles each Shader resource on its own, so a copy of the code compiles
   again.
2. Call `views.warm_up(scene, node)`. The view draws the node once, where no camera of the race sees
   it, and then frees it.

A Node3D goes in front of the warm-up's camera, on `LAYER_WARM_UP`. A CanvasItem goes in the
warm-up's 2D picture, so a Control needs a size. A hidden node draws nothing. The kind of node
matters: a MultiMesh or particles draw with another program than a single mesh.

The call is refused as `add_node` is, for a node that is neither a Node3D nor a CanvasItem, and once
the view has loaded. Only `race_scene` comes before that. `game/plugins/boost/` warms up its blur.

### The frame

The frame is read-only. It has these keys:

| Key | Value |
|---|---|
| `alpha` | 0 to 1: how far the picture is from the last tick to the next |
| `tick` | The race's tick (`state.game_frame`) |
| `fps` | Ticks per second |
| `time` | The race's clock at this picture, in seconds ([The frame's time](#the-frames-time)) |
| `replaying`, `demo` | True while a replay or the idle demo plays |
| `seat` | 0 for the race's view, 1 for a seat view |
| `followed` | The car that the cameras follow: 0 the player, 1 the opponent |
| `root` | The Node3D that holds plugin nodes. Add to it with `add_node` |
| `camera` | The live Camera3D, placed after the cameras ran |
| `camera_mode` | The original mode 0 to 3. For a plugin camera, its `like` |
| `plugin_camera` | The plugin camera's id, or "" |
| `dashboard` | True when the dashboard shows |
| `dashboard_picture` | A copy of the dashboard's 320x200 Image, null without a dashboard. Its red channel times 255 is a `palette` index, and alpha 0 is see-through |
| `gear_box` | True while the gear box is drawn over `dashboard_picture` |
| `tile_drawings` | `Callable(col, row) -> Array`: the original's drawings of a tile ([A tile's drawings](#a-tiles-drawings)). Feature `tile_drawings` |
| `fresh` | True in a plugin camera's `place` when that camera did not draw the picture before. That happens when it was just switched to, when the followed car changed, when the race restarted or jumped, or when the truck's drive at the start ended. False everywhere else, `race_frame` included. Feature `camera_fresh` |
| `ground` | `Callable(at: Vector3) -> float`: the height of the ground or road under the point `at`, both in the frame's units. It runs the original's probe without plugin code. Feature `ground` |
| `cars` | One read-only Dictionary per car, the player first ([Each car](#each-car)) |
| `path` | The track's path pieces, read-only ([The track's path](#the-tracks-path)). Empty without a track. Feature `track_path` |
| `steering_wheel` | The cockpit's wheel ([The steering wheel](#the-steering-wheel)) |
| `moving` | The crash pieces and the start truck shown now, as Node3D |
| `track_changes` | The number of times a sign has fallen or stood up again. It changes when the track's drawings change |
| `track_drawings` | Every drawing of the track: terrain, fences, elements, and signs. Each read-only Dictionary has `transform` (the drawing's Transform3D in the scene), `shape_name`, `shape`, `paint`, `animated` (true when its drawing changes as it turns), and `sign` (the sign's index, or -1) |
| `signs_standing` | A read-only Array of bool: whether each sign stands now, indexed by a drawing's `sign` |
| `animated_paint` | The paint that the animated elements show now, one of `TrackScenery.ANIMATED_PAINT` |
| `palette` | The game's 256 colours (`SDMAIN.PVS`, chunk `!pal`) that the drawings use |
| `entities`, `attachments` | Read-only copies of the race's entities and of each car's attachments, with their nodes ([simulation.md](simulation.md)). Empty without race plugins |

The camera and the cars' nodes are the live ones. You can read them, for example to unproject a
point. You can also move them for this picture only, because the next picture places them again. To
move the camera, use the `camera_offset` hook, which also keeps the field of view right.

### The frame's time

`time` is (`tick` - 1 + `alpha`) / `fps`, and never below 0. It is not the wall clock:

- It stands while the race stands.
- It goes back when a replay jumps.
- When a stopped race moves again, `time` holds its value until the race passes it. The last picture
  before the stop was drawn at `alpha` 1, and the next one starts near 0.

### Each car

Each car's Dictionary has these keys:

| Key | Value |
|---|---|
| `node` | The car's Node3D, at its drawn pose |
| `transform` | Its Transform3D in the scene |
| `body` | The interpolated body position (`car_posWorld1 >> 6`), in original units and axes |
| `heading` | Radians |
| `piece`, `next_piece` | The last path piece reached, and the one the car makes for next. `piece` is -1 for the computer driver |
| `arrow`, `going_back` | The guide's arrow (0 none, 1 left, 2 right, 3 wrong way) and whether the car goes back along the path. 0 and false for the computer driver |
| `speed` | 256 per mph |
| `mph`, `rpm`, `gear` | The speed in mph, the engine's rpm, and the current gear |
| `steering` | The steering wheel, -240 to 240, positive to the right |
| `wheel_angle` | The front wheels' turn, in radians |
| `crash` | 0 running, 1 crashed, 2 in water, 3 finished |
| `braking`, `on_ground` | Booleans |
| `respawned` | The tick of the car's last respawn (`sim.respawn`), -1 for none |
| `drawn` | False while hidden. The cockpit camera hides the car that it sits in |
| `wheels` | The four drawn wheel centres in the scene, the front two first, with steering and suspension |
| `wheel_contacts` | Where each wheel touches the ground: its centre minus its radius along the car's down |
| `wheel_radius` | The largest wheel radius, in scene units |
| `rear` | On the car's centre line at the shape's lowest z, at the rear wheels' height |
| `front` | On the car's centre line at the shape's highest z, at the front wheels' height |

A car shape without the original's 24 wheel vertices has empty `wheels` and `wheel_contacts`, a
`wheel_radius` of 0, and `rear` and `front` at the car's origin.

### The track's path

`path` holds one read-only Dictionary per path piece, in path order, with these keys:

| Key | Value |
|---|---|
| `col`, `row` | The piece's anchor tile, with `row` counted from the south as in `item_at` |
| `element` | The element id. A plugin piece gives its stand-in |
| `next`, `fork` | The next piece, and the second one at a split. -1 for none |
| `tiles` | A Rect2i of the tiles the piece covers |
| `centre` | The piece's centre in original units: x is east, and y is Z, north |

The world is drawn at (x, y, -z). So a map with north up uses Godot's (x, z) as its screen x and y.

### The steering wheel

`steering_wheel` describes the cockpit wheel of this view's car. It is {} without a dashboard. Its
points are Vector2 in window pixels:

| Key | Value |
|---|---|
| `centre` | The wheel's centre. It is often below the picture, because a big wheel shows only its top |
| `hub` | The centre, moved up to the picture's bottom row when it is below |
| `mark` | The steering mark now |
| `radius` | A Vector2: the half width and the half height. An original pixel is not square |
| `shown` | True when the dashboard is drawn this picture |
| `original` | The centre in the 320x200 picture (`Dashboard.wheel_centre`) |

### A tile's drawings

`frame["tile_drawings"].call(col, row)` returns the original's drawings of the element on that tile
and of its overlay, for this view. `col` and `row` count from 0, and the row counts from the south.
Each entry is a read-only Dictionary:

| Key | Value |
|---|---|
| `transform` | The drawing's Transform3D in the scene |
| `shape_name` | The shape's four-character name |
| `paint` | The paint the drawing uses (0 for an animated one) |
| `shape` | The `StuntsShape`, to build a mesh from its polygons |

A `StuntsShape` gives `verts`, its vertices, and `prims`, its primitives. Each primitive is a
Dictionary with `type`, `flags`, `materials` (one per paint job), and `indices` (into `verts`).

A multi-tile element answers on each tile it covers. The array is empty for a tile without an element,
and for an element that a plugin's model replaces. To draw over a road, build a mesh and add it with
`views.add_node`, with the drawing's `transform`. `game/plugins/path_indicator/` does this.

### Pause and jump notifications

Two call hooks (feature `view_events`) help view code that keeps its own time or state. Each gets a
read-only Dictionary after the race's state changes, before the next picture's `race_frame`. Neither
runs for a seat view.

`race_pause` runs when the race starts or stops standing still. The game checks it every frame, also
while the race stands. The race stands still in these cases:

- The drive is left, at its end or with Esc to the replay panel.
- A full replay buffer asks what to do.
- A replay is stopped.

| Key | Value |
|---|---|
| `paused` | True when the race now stands still |
| `tick` | The race's tick |
| `replaying` | True while a replay plays |

`replay_jump` runs when the replay panel or View Replay puts the race's state at another tick. The
jump goes back, or forward from a later saved copy past ticks that did not run. The race then runs
on to the panel's target in the ticks after the jump.

| Key | Value |
|---|---|
| `from` | The tick before the jump |
| `to` | The tick that the state was put at. It is not the panel's target |
| `restart` | True when `to` is 0 |

## Shading the race's drawings

A shading stage is GLSL that the game puts into every drawing shader of the race: the track, the
track's decals, the cars, the crash pieces, and the start truck. The stage sets the colour of each
pixel. It also sets what the drawings write for a depth camera. `game/plugins/shadows/` uses a stage
to draw sun shadows.

```gdscript
views.set_shading({"code": code, "ground": true})   # feature "drawing_shading"
views.set_shading({})                                # lets go
```

| Key | Value |
|---|---|
| `code` | Required. A String of GLSL that defines the two functions below |
| `ground` | A bool. True also shades the sky's ground ([The sky's ground](#the-skys-ground)). Default: false |
| `material` | A bool. True gives `stage_shade` two more arguments ([The stage's functions](#the-stages-functions)). Default: false. It needs the feature `shading_material` |

One plugin holds the stage at a time. The call is refused while another plugin holds it, and for a
stage whose `code` is not a String or whose `ground` or `material` is not a bool. When the plugin
lets go or is switched off, the drawings get their own colours back at once.

### The stage's functions

`code` must define two functions:

| Function | Returns |
|---|---|
| `vec3 stage_shade(vec3 colour, vec3 world, vec3 facing)` | The colour to draw. `colour` is the drawing's palette colour, `world` is the point in the scene, and `facing` is the face's normal on the camera's side. `facing` is zero for spheres and lines |
| `vec3 stage_depth(vec3 world)` | The colour that a drawing writes for a depth camera |

When `material` is true, `stage_shade` takes two more arguments:

```glsl
vec3 stage_shade(vec3 colour, vec3 world, vec3 facing, int material, vec3 eye)
```

| Argument | Value |
|---|---|
| `material` | The material number of a track face in the original's files. A decal gets the number of its face. The sky's ground and the decals on it get `MaterialColors.GROUND`. Every other drawing gets -1 |
| `eye` | The vector from the camera to the point |

### One stage per view

The game compiles the stage once for each view, with `STAGE_SEAT` defined as the view's number:

| `STAGE_SEAT` | View |
|---|---|
| 0 | The race's view |
| 1 | A seat view ([Race containers and seat views](#race-containers-and-seat-views)) |
| 2 (`ViewRegistry.MENU_VIEW`) | The car menu's car ([The car menu](#the-car-menu)) |

Put the code for one view inside `#if STAGE_SEAT == N` to give it uniforms of its own.

### The sky's ground

When `ground` is true, the sky's ground below the horizon also takes `stage_shade` wherever no
drawing covers it:

- `world` is the point at height 0 that the pixel shows.
- `facing` points up.
- The game draws the ground in the 3D scene, on layer 1.
- The ground stays behind every drawing, as the original's fill does.
- The decals on the ground take `stage_shade` too.
- The clouds never take the stage.

### Shader globals

`code` can declare `global uniform`s. Add each one before you call `set_shading`:

```gdscript
views.add_shader_global("example_sun", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.UP)
views.set_shader_global("example_sun", sun)
```

| Call | Refused for |
|---|---|
| `views.add_shader_global(global_id, type, value)` | An empty id, or an id that this plugin, another plugin, or the game's project already has |
| `views.set_shader_global(global_id, value)` | A global the plugin did not add |
| `views.remove_shader_global(global_id)` | A global the plugin did not add |

Switch-off takes out the stage first, then the plugin's globals.

### The car menu

The car menu's turning car takes the stage as view 2. Its drawing is on `LAYER_CAR`. The
`car_menu_frame` call hook (feature `car_menu_frame`) runs for each picture of the car. It gets a
read-only frame with these keys:

| Key | Value |
|---|---|
| `root` | The Node3D in the car's own world for plugin nodes, such as a depth camera's SubViewport |
| `camera` | The car menu's Camera3D |
| `car` | The turning car's Node3D, with its body, wheels, and lines below it |
| `seat` | `ViewRegistry.MENU_VIEW` |
| `palette` | The game's 256 colours |

`add_node` and `add_overlay` take this frame too. Its overlay layers lie over the car's picture and
behind the car.

### Render layers

Each kind of drawing is on its own render layer. The race's camera sees every layer except
`LAYER_WARM_UP`.

| Layer | Drawings |
|---|---|
| 1 | Plugin nodes, plugin models, the clouds, and the sky's ground |
| `ViewRegistry.LAYER_TRACK` (2) | The track's drawings and signs |
| `ViewRegistry.LAYER_CAR` (3) | Car 0 with its wheels and lines. Car 1 is on layer 4 |
| `ViewRegistry.LAYER_MOVING` (5) | The crash pieces and the start truck |
| `ViewRegistry.LAYER_WARM_UP` (19) | Copies of the cars and the plugins' [warm-up](#warming-up-shaders) nodes, drawn once as the race loads, so that Godot compiles their shaders then. A camera that draws the picture leaves this layer out |
| `ViewRegistry.LAYER_DEPTH` (20) | No drawing. It marks a depth camera |

### Depth cameras

A depth camera has `LAYER_DEPTH` in its `cull_mask` and not layer 1. For a depth camera, the game's
drawings act like this:

- They write `stage_depth` and skip face culling.
- Lines and decals write nothing. The face under a decal writes for it.
- A dithered face writes its whole surface.

A camera that draws the picture always sees layer 1, as Godot's default `cull_mask` does.

To make a depth camera:

1. Put the camera in a SubViewport that shares the view's `World3D`.
2. Add the SubViewport with `add_node`.
3. Set the camera's `cull_mask` to `ViewRegistry.layer_bit(ViewRegistry.LAYER_DEPTH)` plus the
   `layer_bit` of each layer it draws. Leave layer 1 out. Plugin nodes and models use their own
   materials, so they neither take the stage nor write its depth.

Godot's Compatibility renderer converts every colour that a 3D shader writes. In each 8-bit channel,
codes 1 to 55 come back changed, and codes 0 and 56 to 255 come back exact. Store depth only in codes
56 to 255.

## The track's surface

A track surface is GLSL that sets the colour of each pixel on the track's solid faces. The see-through
faces, such as a pipe's walls, keep their plain colour. A track surface runs after the shading stage. `game/plugins/textures/` uses a track surface to draw flecks on asphalt,
crumbs on dirt, grit or cracks on ice, blades on grass, and waves on water.

```gdscript
views.set_track_surface({"code": code, "ground": true})   # feature "track_surface"
views.set_track_surface({})                               # lets go
```

| Key | Value |
|---|---|
| `code` | A String of GLSL that defines `surface_shade`. Default: `""`, plain faces |
| `ground` | A bool. True also colours the sky's ground and the decals on the ground. Default: false |
| `sky` | A String of GLSL that defines `sky_shade`. It colours the sky ([The sky's colour](#the-skys-colour)). Default: `""`, a flat sky |

A track surface needs `code`, `sky`, or both. `ground` needs `code`.

`code` must define this function:

```glsl
vec3 surface_shade(vec3 colour, int material, int part, vec3 world, vec3 facing, vec3 eye)
```

The function returns the colour to draw. It gets these arguments:

| Argument | Value |
|---|---|
| `colour` | The face's colour after the shading stage, or the colour of a decal on the face. To keep the shadows, multiply this colour |
| `material` | The face's material number in the original's files |
| `part` | The part of the track that the face belongs to, as one of the defines below |
| `world` | The point in the scene |
| `facing` | The face's normal on the camera's side |
| `eye` | The vector from the camera to the point |

The game defines these values of `part` ahead of your code:

| Define | The face belongs to |
|---|---|
| `PART_TERRAIN` | The terrain: grass, hills, water, and the base under an element on a hill |
| `PART_FENCE` | A fence at the track's edge |
| `PART_ELEMENT` | Anything else: a road, a building, or a plant |
| `PART_SIGN` | A sign |

A decal on a face takes the track surface too, with the material and the part of its face. When
`ground` is true, [the sky's ground](#the-skys-ground) and the decals on the ground take it with the
material `MaterialColors.GROUND` and `PART_TERRAIN`. The cars, the lines, and the depth cameras
never take it.

The game compiles the track surface once for each view, with the same `STAGE_SEAT` as the shading
stage ([One stage per view](#one-stage-per-view)).

One plugin holds the track surface at a time. The call is refused while another plugin holds it, and
for a track surface whose `code` or `sky` is not a String or whose `ground` is not a bool. It is also
refused for a track surface with neither `code` nor `sky`, and for one with `ground` but no `code`. When the plugin
lets go or is switched off, the track gets its own colours back at once.

### The sky's colour

`sky` must define this function:

```glsl
vec3 sky_shade(vec3 colour, vec3 ray)
```

`colour` is the flat sky colour. `ray` is the unit vector from the camera through the pixel, with y
up, so the gradient follows the camera's pitch and roll. The function runs only where the sky shows:
not on the ground and not on the mountains. In a `set_picture` picture of the horizon, every pixel of
exactly the flat sky colour counts as sky. The sky's shader holds `sky` alone, never `code`, and
`sky` works without `ground`. With no `sky` the sky stays flat. Start the name of every function of
your own with your plugin's id.

### Limits on the code

- Your functions cannot read the built-ins of `fragment()`, such as `PROJECTION_MATRIX` and
  `VIEWPORT_SIZE`. Use the arguments, or pass the value in a shader global
  ([Shader globals](#shader-globals)).
- The track surface and the shading stage share one shader, and another plugin may hold the stage.
  Start the name of every function, constant, and uniform of your own with your plugin's id.

## Decals on the track

A decal is a flat polygon in one colour that lies on a face of a track drawing, or on the ground.
The game draws it just above its face, below the face's markings, and hides it whenever it hides
the face. `game/plugins/baked_shadows/` draws the track's shadows as decals.

```gdscript
var decals := [{"drawing": 12, "face": 3, "polygon": corners, "colour": shadow}]
views.add_track_decals(frame, "shadows", decals)   # feature "track_decals"
views.set_track_decals_shown(frame, "shadows", false)
views.remove_track_decals(frame, "shadows")
```

`frame` is a `race_frame` or `seat_frame` frame. Each view has its own decals, and the view frees
them when it goes. Switch-off removes them too.

Each decal is a Dictionary:

| Key | Value |
|---|---|
| `drawing` | The drawing's index in the frame's `track_drawings`, or -1 for the ground |
| `face` | The index of the polygon in the drawing's `shape.prims`. Not used for the ground |
| `polygon` | A PackedVector3Array of at least three corners on the face, in the scene. The game moves each corner onto the face as it draws the face, so a marking's decal lies on the marking |
| `colour` | A Color, before the [shading stage](#shading-the-races-drawings) and the track surface change it. A dithered face keeps its dither pattern |

Give convex polygons. The game draws a decal on the ground as a fan from its first corner, so a
concave one comes out wrong there.

The ground's decals show only where no drawing covers the ground, and below the horizon. Use them
for what lies on the grass beyond the track's own drawings.

| Call | Refused for |
|---|---|
| `views.add_track_decals(frame, decal_id, decals)` | A frame that is not a race view's, an empty id, an id that any plugin already has in that view, and a decal that has the wrong keys, fewer than three corners, a drawing that is not there, a face that the game does not draw, or a face of an animated drawing that some of its paints (`TrackScenery.ANIMATED_PAINT`) draw differently |
| `views.remove_track_decals(frame, decal_id)` | A set that this plugin did not add in that view |
| `views.set_track_decals_shown(frame, decal_id, shown)` | A set that this plugin did not add in that view |

A refused `add_track_decals` adds none of the set's decals. The game splits a set into squares of
10 by 10 tiles (`TrackDecals.BLOCK`) and skips the squares out of view. Each square in view takes up
to three draw calls: one for plain faces, one for dithered faces, and one for the ground. Add many
decals in one set rather than many sets.

Decals are on layer 1, so depth cameras leave them out, and they cast no shadow.

## Race containers and seat views

A plugin can put the race's picture into a Control of its own. It can also add a second picture of
the same race, from the opponent's car. `game/plugins/split_screen/` does both, in `main.gd` and
`split_view.gd`.

### The race container

```gdscript
views.set_race_container(_contain)   # feature "race_container"

func _contain(view: RaceViewApi) -> Control:
	if not view.human_opponent():
		return null
	var keys := {}
	for action: String in CAMERA:
		keys[action] = CAMERA[action]["code"]
	var split_view := files.load_script("split_view.gd")
	if split_view == null:
		return null
	var split: Control = split_view.new(view, keys)
	if not split.placed:
		split.free()
		return null
	return split
```

The game calls `make(view)` as each race's picture goes into the window:

- Return a Control to put in the picture's place.
- Return null to put the picture in the window alone.
- For anything else, the game logs a warning and puts the picture in the window alone.

One plugin holds the container at a time. While another plugin holds it, the call is refused.
`Callable()` lets go.

The Control must hold the picture. Call `view.put_in(parent)`, for example with a SubViewport that
has its own world. Then, once the Control is in the tree, `view.add_seat_view(parent, keys)` draws
the race from the opponent's car in `parent`. It returns that picture's `RaceViewApi`:

```gdscript
placed = leader.put_in(_port(0))
# later, in _ready
second = leader.add_seat_view(_port(1), keys)
```

### Seat views

A seat view works like this:

- It has its own scene, HUD, dashboard, and camera settings. It reads the race's trackside and track
  cameras.
- It has no sound.
- Its only input is its camera actions. `keys` maps the plugin's own actions to camera keys:
  `"c"` next, `"d"` dashboard, `"t"` follow, and `"1"` to `"4"` the original modes.
- The race's picture steps the race. The seat view only draws.
- It offers the plugin cameras on its camera keys. A camera's `place` then gets the seat view's frame,
  with `seat` 1.

The seat view's pictures go to the `seat_frame` hook in place of `race_frame`. The frame has the same
keys, with the seat view's own camera and root. Of the other view hooks, only `camera_mode` and
`camera_offset` see the seat view, with `seat` 1. A plugin that draws in each view joins both
`race_frame` and `seat_frame`. A meter and the wide dashboard's sides are examples.

### RaceViewApi

A `RaceViewApi` is one race picture. Once the picture is gone, every call returns its failure value
with no warning.

| Call | What it does |
|---|---|
| `human_opponent() -> bool` | True when a second player drives the opponent's car, picked as the opponent menu's own entry. It answers before the race is made too |
| `put_in(parent) -> bool` | Puts the picture in `parent`, sharing the window. Refused for no parent, or for a picture that has a place already |
| `add_seat_view(parent, keys) -> RaceViewApi` | The seat view described above. Null, with a warning, for no parent, for a key that is not a camera key, or for an action that is not the plugin's. Null with no warning on a seat view, or without an opponent |
| `set_shares_window(on) -> bool` | While a picture shares the window, the replay panel lies over the picture and takes no rows of the 3D view. `put_in` and `add_seat_view` set it |
| `camera() -> Dictionary` | `{mode, plugin_camera, dashboard}`: the original mode 0 to 3, the plugin camera's id or "", and the dashboard switch. Empty before the race is made |
| `set_camera(camera) -> bool` | Sets the camera from `camera()`'s keys. A plugin camera that is missing gives way to `mode`. Refused for a mode outside 0 to 3. False with no warning before the race is made |
| `panel_moves_camera() -> bool` | True while the race stands still or a replay plays. Then the replay panel's camera keys move the camera |
