Covers: game/modding/api/views_api.gd, game/modding/api/race_view_api.gd, game/modding/view_registry.gd, game/view/plugin_views.gd, game/view/frame_root.gd, game/view/drive_camera.gd, game/view/track_scenery.gd (tile_drawings), game/view/race_lighting.gd, game/view/car_view.gd, game/view/drawing_shading.gd, game/view/sky_view.gd (ground shading), game/menu/menu_car.gd (car_menu_frame), game/sim/dashboard.gd (update, wheel_centre), game/view/hud.gd (finish_at_once), game/sim/track_map.gd (path), game/sim/car_sim.gd (path_piece, next_path_piece, arrow, going_back, respawn_tick)

# Views, cameras and the HUD

Nothing on this page can change a race or a replay. The picture is drawn outside the simulation. A
plugin with only the `view` layer keeps its races in the high score tables and writes no replay
sidecar.

The `views` group has two kinds of calls:

- Table calls, made in `_plugin_loaded` or `_menus_ready`, before the first race. Each race reads
  the tables when it is made. They say which classes draw the sky, the HUD, the cars and the track.
  They also hold the models per track element, the plugin cameras, the post-process passes, the
  sharper pictures, the shader globals, the race container, the dashboard and the shading.
- Node calls, `add_overlay` and `add_node`, made with a frame that a view hook passed. They put your
  nodes in that view, which frees them when it goes.

Switching the plugin off undoes all of it. A plugin's second call for the same place replaces its
own. [`docs/plugin_examples/views/`](../plugin_examples/views/) adds a camera and a pass.

## Layers of the picture

From back to front, the picture has these layers:

1. The sky, on CanvasLayer -1, behind the 3D scene.
2. The 3D scene: the track, the cars and the plugin nodes, sorted by depth.
3. The race's HUD, on CanvasLayer 0.
4. The plugin overlays, above the HUD, sorted by order.
5. The menus and the replay panel, on CanvasLayer 1.
6. The post-process passes, on CanvasLayer 100.

## Replacing or wrapping what draws the race

Entries make the race's picture: `sky_view`, `hud`, `dashboard`, `track_scenery`, `car_view`,
`debris_view`, `track_mesh`, `shape_mesh` and `lighting`. [view-entries.md](view-entries.md) lists
each entry's base class and arguments.

`views.set_view_entry(entry_name, make)` puts `make` in the entry's place. `make` gets the entry's
arguments and then `below`, the Callable that it replaces, which takes the same arguments. It can
return an object of its own, or call `below` and change the result. The result must be the entry's
base class or a subclass of it. Anything else logs a warning, and the race uses the game's own
object. Only `dashboard` may return null, for no dashboard. `Callable()` takes the plugin's entry
out. An unknown entry name returns false with a warning.

An entry whose first argument is the race's view gets a `RaceViewApi`
([Race containers and seat views](#race-containers-and-seat-views)). This wrap is from
`game/plugins/split_screen/main.gd`:

```gdscript
views.set_view_entry("hud", func(view: RaceViewApi, base: Callable) -> Hud:
	var hud: Hud = base.call(view)
	hud.finish_at_once = view.human_opponent()
	return hud)
```

Several plugins can set the same entry. In load order, each one wraps the one before it. When a
plugin is switched off, the entry is built again from the game's own, with the other plugins' wraps.

The game runs each entry's `make`, model `make`, camera `place` and race container `make` as the
code of the plugin that set it. So what such a callable makes belongs to that plugin
([lifecycle.md](lifecycle.md)).

### Notes per entry

- `lighting` (`RaceLighting`): override `environment(sky)` to return your own Environment. `sky` is
  the sky colour. Make `own_sky()` return true to leave out the original's horizon. Override
  `finish(root, world_env)` to add lights after the race's scene under `root` is built. The game's
  drawings are unshaded, so your lights reach only your own materials. To light the game's
  drawings, give them materials with `RaceLighting.each_mesh(root, fn)`. The meshes change while the race runs, so only
  `material_overlay` and `material_override` last. Both lose `TrackMesh`'s shader culling of sectors,
  one-sided faces and z-bias children.
- `car_view` (`CarView`): your class calls `super.setup(...)`. That call sets `shape` and `node`, the
  MeshInstance3D that the race places and hides. After it, you can clear `node.mesh` and add your own
  model under `node`. `update_wheels(sim, camera)` runs for each picture.
- `track_mesh` and `shape_mesh`: the two renderers. They also draw the 3D in the menus: the car menus'
  car, the track menu's preview and the title's shapes. To change one, replace the whole entry with a
  class of your own. To change only the colours, use a shading stage
  ([Shading the race's drawings](#shading-the-races-drawings)).
- `hud` (`Hud`): set `finish_at_once` to true to stop each car's timer at its own finish. The
  original stops the timers only when the race is over. `game/plugins/split_screen/` sets it for a
  second player's race.
- `dashboard`: see the next section.

### The dashboard

`views.set_dashboard_base(make)` (feature `dashboard_base`) makes the game build a subclass of
`Dashboard`. `make()` returns a new instance, which the game fills with the car's pictures. The
subclass may override `update(steering, speed, rpm, knob, changing_gear, gear_timer) -> bool`, which
composes the picture each frame and returns true when it changed. Its `car` is the car's `CarData`.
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

`views.set_dashboard_place(make)` (feature `dashboard_place`) places the dashboard picture.
`make(view_size)` returns its Rect2 in the view for each picture, in place of the original's
320x200 centred at 4:3 (`ViewRegistry.original_rect`). `game/plugins/wide_dash/` uses it to
stretch the dashboard to the window's width.

One plugin holds each of the two at a time. While another plugin holds one, the call returns false
with a warning. `Callable()` lets go. To wrap the `dashboard` entry instead, use `set_view_entry`.

## Models per track element or terrain

```gdscript
views.set_element_model(0x97, _palm)   # every palm tree
views.set_terrain_model(1, _lake)      # every lake tile
```

`make(info) -> Node3D` draws those tiles in place of the original's drawing. Every other id keeps the
original's drawing. If `make` returns something that is not a Node3D, the game logs a warning and
draws the original. An id with no element or terrain returns false with a warning, and `Callable()`
takes the plugin's model out.

The node is placed and turned as the original's shape. The scale is `ShapeMesh.SCALE`, 0.01 per
original unit, so a tile is 10.24 wide.

`info` is read-only and has these keys:

| Key | Value |
|---|---|
| `id` | The element or terrain id |
| `track_id`, `terrain` | The tile's track byte and terrain byte |
| `col`, `row` | The tile, rows counted from the south |
| `rotation` | In 1/1024 turns, to the left |
| `height` | Original units |
| `position` | The node's place in the scene |
| `span` | The element's tile span flag (`TrackObjects.TABLE`) |
| `plugin`, `piece`, `stand_in` | Only on a plugin piece's tiles |

A plugin piece's own model is the `model` key of `race.add_piece`'s spec
([track-pieces.md](track-pieces.md)).

The last model set for an id is drawn. When its plugin is switched off, the one set before it comes
back.

## Plugin cameras

From the views example:

```gdscript
views.add_camera("helicopter.camera", {"label": "Helicopter", "place": _place})

func _place(frame: Dictionary) -> Transform3D:
	var car: Transform3D = frame["cars"][frame["followed"]]["transform"]
	var heading := Basis(Vector3.UP, car.basis.get_euler(EULER_ORDER_YXZ).y)
	var eye := car.origin + heading.z * BEHIND + Vector3(0, ABOVE, 0)
	return Transform3D(Basis.looking_at(car.origin - eye, Vector3.UP), eye)
```

`views.add_camera(camera_id, spec)` returns false, with a warning, for an empty or taken id or a spec
without `place`. [view-entries.md](view-entries.md) lists the spec keys.

The camera key (C) and the replay panel's camera button go through the cameras in this order: the
original's modes 0, 1, 2 and 3, then the plugin cameras in the order added, then mode 0 again.
A seat view offers the plugin cameras too. Both views can show one camera at once, so keep any
state that lasts between pictures per `frame.seat`.

The feature `camera_stand_ins` adds three keys. They set where a camera sits in that order, whether it
shows in replays and whether it has its own dashboard switch:

| Key | Value |
|---|---|
| `replaces` | An original mode, 0 to 3. The camera takes that mode's place on C, and the mode's F key picks it. Several cameras that replace the same mode follow each other in the order they were added. `like` defaults to this mode |
| `replays` | False leaves the camera out while a replay or the idle demo plays. The replaced mode then comes back on C, and a view that showed the camera switches to its `like` |
| `dashboard` | Gives the camera its own dashboard switch, which starts at this value. D changes only that switch while the camera shows. Without this key, the camera uses the switch of the original modes |

`game/plugins/chase_cam/` replaces modes 1, 2 and 3 in drives, each without the dashboard at first.
Its TV camera returns null from `place`, so it shows the original track camera:

```gdscript
views.add_camera("chase_cam.tv", {"label": "TV", "replaces": 3, "replays": false,
	"dashboard": false, "place": _keep_original_pose})
```

`place(frame)` returns the camera's pose for each picture. Its `frame` is made fresh, with the cars
already placed. A `place` that returns null keeps the pose of the mode `like`. The game reads the
mode in many places: the sound, the replay panel, the cockpit's car hiding and the idle demo. In all
of them a plugin camera acts as the original mode `like` (0 to 3, default 2). So nothing that the
game keeps or records ever holds a plugin camera.

The `camera_mode` filter hook (`func _camera_mode(mode: int, seat: int) -> int`) sees each original
mode before a view sets it. `seat` is 0 for the race's view and 1 for a seat view. Return the mode or
another of the four.

The `camera_offset` filter hook (feature `camera_offset`) runs for each picture of a race view, after
the game placed the camera. It gets `{turn, widen}`, the seat and the picture's frame, and returns them
changed or as they were:

```gdscript
func _camera_offset(offset: Dictionary, seat: int, frame: Dictionary) -> Dictionary:
	var out := offset.duplicate()
	out["turn"] = Vector3(0.0, sin(frame["time"] * 40.0) * 0.004, 0.0)
	out["widen"] = 1.1
	return out
```

`turn` is a Vector3 of Euler angles in radians, turned about the camera's own axes. `widen` is
1 for the original's view. The field of view, or the size of the dashboard's frustum, is multiplied by
it. The widen is limited so the field of view stays within Godot's 1 to 179 degrees. The next
picture places the camera again, so nothing builds up. A plugin that returns nothing changed
leaves the original's camera. `game/plugins/boost/` shakes and widens the view this way.

The `camera_changed` call hook runs when a picture's mode, plugin camera, followed car or dashboard
differs from the picture before. It does not run for the first picture.

## Post-process passes

```gdscript
var material := ShaderMaterial.new()
material.shader = shader   # a canvas_item shader reading hint_screen_texture
views.add_pass("helicopter.corners", material, 0, "race")
```

`views.add_pass(pass_id, material, order := 0, scope := "both")` adds a full-screen ColorRect with
your material. It draws over the final picture: the race, the overlays and the menus. The lowest
order draws first, and equal orders draw in the order added. The call returns false, with a warning,
for an empty or taken id or another scope. `views.remove_pass(pass_id)` takes out one of the
plugin's passes. With no pass, the game makes no layer at all.

`scope` says when the pass shows:

| Scope | Shows |
|---|---|
| `"both"` (default) | Always |
| `"race"` | While a race's picture is on screen: a drive, the replay panel or the demo |
| `"menus"` | At all other times |

To change a pass's scope, remove it and add it again. It then comes after the others of its order.

The game sets these uniforms when the window's size changes. Declare the ones that you read.

| Uniform | Value |
|---|---|
| `original_size` | vec2 (320, 200) |
| `window_scale` | Window pixels per original pixel, across and down |
| `original_rect` | vec4: where the 320x200 picture lies in the window |

## Sharper pictures

`views.set_picture(original, image)` draws a 2D shape of the game files from `image` instead.
Examples are a menu picture or a horizon strip. The game finds the shape by its chunk's bytes, so
pass the original's bytes, read with `game_files.load_res` ([data-and-services.md](data-and-services.md)).
A null `image` takes the plugin's picture out.

The image must be the shape scaled by a whole number, the same across and down. The call returns
false, with a warning, for any other size and for bytes that are not a picture. The image keeps its
own colours. Where the shape is transparent, the image is transparent too.

## The race's scene, frames and nodes

`race_scene` (call) runs once, after a race's scene is built. It gets a read-only Dictionary with
`root` (the Node3D that holds plugin nodes), `camera` (the race's Camera3D) and `cars` (how many cars
race).

`race_frame` (call) runs after each picture of the race is drawn. It gets the `frame`. Both
dictionaries are frames for the node calls:

```gdscript
var _label: Label

func _race_scene(scene: Dictionary) -> void:
	_label = Label.new()
	views.add_overlay(scene, _label, 5)

func _race_frame(frame: Dictionary) -> void:
	var car: Dictionary = frame["cars"][frame["followed"]]
	_label.text = "%d mph  gear %d" % [int(car["mph"]), car["gear"]]
```

- `views.add_overlay(frame, node, order := 0)` puts a Control in the frame's view, in the layer of
  `order`. Each layer is a Control over the view's whole rectangle, above the HUD and below the
  menus, and a lower order lies further back.
- `views.add_node(frame, node)` puts a node under the frame's `root`, in the view's 3D world.

Both return false, with a warning, for a dictionary that is not a view's frame and for a node that
is null or has a parent. The view frees the nodes when it goes, and switch-off frees them too. A
plugin may free them sooner itself.

### The frame

The frame is read-only. It has these keys:

| Key | Value |
|---|---|
| `alpha` | 0 to 1: how far the picture is from the last tick to the next |
| `tick` | The race's tick (`state.game_frame`) |
| `fps` | Ticks per second |
| `time` | The race's clock at this picture, in seconds: (`tick` - 1 + `alpha`) / `fps`. See below |
| `replaying`, `demo` | True while a replay or the idle demo plays |
| `seat` | 0 for the race's view, 1 for a seat view |
| `followed` | The car that the cameras follow: 0 the player, 1 the opponent |
| `root` | The Node3D that holds plugin nodes; add to it with `add_node` |
| `camera` | The live Camera3D, placed after the cameras ran |
| `camera_mode` | The original mode 0 to 3. For a plugin camera, its `like` |
| `plugin_camera` | The plugin camera's id, or "" |
| `dashboard` | True when the dashboard shows |
| `dashboard_picture` | The dashboard's 320x200 Image, null without a dashboard. Its red channel times 255 is a `palette` index, and alpha 0 is see-through. Read it; don't change it |
| `gear_box` | True while the gear box is drawn over `dashboard_picture` |
| `tile_drawings` | `Callable(col, row) -> Array`: the original's drawings of a tile. See below |
| `fresh` | True in a plugin camera's `place` when that camera did not draw the picture before: it was just switched to, the followed car changed, or the race restarted or jumped. False everywhere else, `race_frame` included. Feature `camera_fresh` |
| `ground` | `Callable(at: Vector3) -> float`: the height of the ground or road under the point `at`, both in the frame's units. It runs the original's probe without plugin code. Feature `ground` |
| `cars` | One read-only Dictionary per car, the player first. See below |
| `path` | The track's path pieces, read-only. See "The track's path" below. Empty without a track |
| `steering_wheel` | The cockpit's wheel. See below |
| `moving` | The crash pieces and the start truck shown now, as Node3D |
| `track_changes` | The number of times a sign has fallen or stood up again. It changes when the track's drawings change |
| `track_drawings` | Every drawing of the track: terrain, fences, elements and signs. Each read-only Dictionary has `node`, `shape_name`, `shape`, `paint`, `animated` (true when its drawing changes as it turns) and `sign` (the sign's index, or -1) |
| `animated_paint` | The paint that the animated elements show now, one of `TrackScenery.ANIMATED_PAINT` |
| `palette` | The game's 256 colours (`SDMAIN.PVS`, chunk `!pal`) that the drawings use |
| `entities`, `attachments` | Read-only copies of the race's entities and of each car's attachments, with their nodes ([simulation.md](simulation.md)). Empty without race plugins |

`time` is never the wall clock. It stands while the race stands, and it goes back when a replay
jumps. When a stopped race moves again, `time` holds its value until the race passes it. The last
picture before the stop was drawn at `alpha` 1, and the next one starts near 0.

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
| `mph`, `rpm`, `gear` | The speed in mph, the engine's rpm and the current gear |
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
| `centre` | The piece's centre in original units: x east, and y is Z, north |

The world is drawn at (x, y, -z), so a map with north up uses Godot's (x, z) as its screen x and y.

`steering_wheel` describes this view's car's cockpit wheel. It is {} without a dashboard. Its points
are Vector2 in window pixels:

| Key | Value |
|---|---|
| `centre` | The wheel's centre. It is often below the picture, because a big wheel shows only its top |
| `hub` | The centre, moved up to the picture's bottom row when it is below |
| `mark` | The steering mark now |
| `radius` | A Vector2: the half width and the half height. An original pixel is not square |
| `shown` | True when the dashboard is drawn this picture |
| `original` | The centre in the 320x200 picture (`Dashboard.wheel_centre`) |

The camera and the cars' nodes are the live ones. You can read them, for example to unproject a
point. You can also move them for this picture only, because the next picture places them again. To
move the camera, use the `camera_offset` hook, which also keeps the field of view right.

### A tile's drawings

`frame["tile_drawings"].call(col, row)` returns the original's drawings of the element on that tile
and of its overlay, for this view. `col` and `row` count from 0, and the row counts from the south.
Each entry is a read-only Dictionary:

| Key | Value |
|---|---|
| `node` | The drawing's MeshInstance3D, a child of the race view with its transform in the scene |
| `shape_name` | The shape's four-character name |
| `paint` | The paint the drawing uses (0 for an animated one) |
| `shape` | The `StuntsShape`, to build a mesh from its polygons |

A `StuntsShape` gives `verts`, its vertices, and `prims`, its primitives. Each primitive is a
Dictionary with `type`, `flags`, `materials` (one per paint job) and `indices` (into `verts`).

A multi-tile element answers on each tile it covers. The array is empty for a tile without an element
and for an element that a plugin's model replaces. To draw over a road, build a mesh and add it with
`views.add_node`, with the drawing's `node.transform`. `game/plugins/path_indicator/` does this.

### Pause and jump notifications

Two call hooks help view code that keeps its own time or state. Each gets a read-only Dictionary
after the race's state changes, before the next picture's `race_frame`.

- `race_pause` runs when the race starts or stops standing still. Its keys are `paused`, `tick` and
  `replaying`. The race stands still while the drive is left (at its end, or with Esc to the replay
  panel), while a full replay buffer asks, and while a replay is stopped. The game checks it every
  frame, also while the race stands.
- `replay_jump` runs when the replay panel or View Replay puts the race's state at another tick. The
  jump goes back, or forward from a later saved copy past ticks that did not run. Its keys are
  `from`, `to` and `restart` (true when `to` is 0). `to` is the tick that the state was put back to.
  It is not the panel's target. The race runs on to the target in the ticks after the jump.

## Shading the race's drawings

A shading stage is GLSL that the game puts into every drawing shader of the race: the track, the
cars, the crash pieces and the start truck. The stage sets the colour of each pixel. It also sets
what the drawings write for a depth camera. `game/plugins/shadows/` uses a stage to draw sun
shadows.

```gdscript
views.set_shading({"code": code, "ground": true})   # feature "drawing_shading"
views.set_shading({})                                # lets go
```

One plugin holds the stage at a time. While another plugin holds it, `set_shading` logs a warning
and returns false. A stage without `code` as a String, or with a `ground` that is not a bool, is
refused the same way. When the plugin lets go or is switched off, the drawings get their own colours
back at once.

`code` must define two functions:

| Function | Returns |
|---|---|
| `vec3 stage_shade(vec3 colour, vec3 world, vec3 facing)` | The colour to draw. `colour` is the drawing's palette colour, `world` is the point in the scene, and `facing` is the face's normal on the camera's side. `facing` is zero for spheres and lines |
| `vec3 stage_depth(vec3 world)` | The colour that a drawing writes for a depth camera |

The game compiles the stage once for each view, with `STAGE_SEAT` defined as the view's number:

| `STAGE_SEAT` | View |
|---|---|
| 0 | The race's view |
| 1 | A seat view ([Race containers and seat views](#race-containers-and-seat-views)) |
| 2 (`ViewRegistry.MENU_VIEW`) | The car menu's car ([The car menu](#the-car-menu)) |

Put the code for one view inside `#if STAGE_SEAT == N` to give it uniforms of its own.

When `ground` is true, the sky's ground below the horizon also takes `stage_shade`. For the ground,
`world` is the point at height 0 that the pixel shows, and `facing` points up. The ground stays
behind every drawing, as the original's fill does. The game then also compiles `code` in a
canvas_item shader, so `code` can use only the built-ins that both kinds of shader have. The clouds
never take the stage.

### Shader globals

`code` can declare `global uniform`s. Add each one before you call `set_shading`:

```gdscript
views.add_shader_global("example_sun", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.UP)
views.set_shader_global("example_sun", sun)
```

- `views.add_shader_global(global_id, type, value)` returns false, with a warning, for an empty id
  or one that another plugin or the game's project has.
- `views.set_shader_global(global_id, value)` and `views.remove_shader_global(global_id)` return
  false, with a warning, for a global the plugin did not add.

Switch-off takes out the stage first, then the plugin's globals.

### The car menu

The car menu's turning car takes the stage as view 2. Its drawing is on `LAYER_CAR`. The
`car_menu_frame` call hook runs for each picture of the car. It gets a read-only frame with these
keys:

| Key | Value |
|---|---|
| `root` | The Node3D in the car's own world for plugin nodes, such as a depth camera's SubViewport |
| `camera` | The car menu's Camera3D |
| `car` | The turning car's Node3D, with its body, wheels and lines below it |
| `seat` | `ViewRegistry.MENU_VIEW` |
| `palette` | The game's 256 colours |

`add_node` and `add_overlay` take this frame too. Its overlay layers lie over the car's picture and
behind the car.

### Render layers and depth cameras

Each kind of drawing is on its own render layer. The race's camera sees every layer.

| Layer | Drawings |
|---|---|
| 1 | Plugin nodes, plugin models and the clouds |
| `ViewRegistry.LAYER_TRACK` (2) | The track's drawings and signs |
| `ViewRegistry.LAYER_CAR` (3) | Car 0 with its wheels and lines. Car 1 is on layer 4 |
| `ViewRegistry.LAYER_MOVING` (5) | The crash pieces and the start truck |
| `ViewRegistry.LAYER_DEPTH` (20) | No drawing. It marks a depth camera |

A depth camera has `LAYER_DEPTH` in its `cull_mask` and not layer 1. For a depth camera, the game's
drawings write `stage_depth` and skip face culling. Lines write nothing, and a dithered face writes
its whole surface. A camera that draws the picture always sees layer 1, as Godot's default
`cull_mask` does.

To make a depth camera, put it in a SubViewport that shares the view's `World3D`, and add the
SubViewport with `add_node`. Set the camera's `cull_mask` to `LAYER_DEPTH` and the layers it draws.
Plugin nodes and models use their own materials. They neither take the stage nor write its depth,
so leave layer 1 out.

Godot's Compatibility renderer converts every colour that a 3D shader writes. In each 8-bit
channel, codes 1 to 55 come back changed, and codes 0 and 56 to 255 come back exact. Store depth
only in codes 56 to 255.

## Race containers and seat views

A plugin can put the race's picture into a Control of its own. It can also add a second picture of
the same race, from the opponent's car. `game/plugins/split_screen/` does both, in `main.gd` and
`split_view.gd`:

```gdscript
views.set_race_container(_contain)   # feature "race_container"

func _contain(view: RaceViewApi) -> Control:
	if not view.human_opponent():
		return null
	return files.load_script("split_view.gd").new(view, _seat_keys())
```

The game calls `make(view)` as each race's picture goes into the window. Return a Control to put in
the picture's place, or null to put the picture in the window alone. One plugin holds the container
at a time; while another holds it, the call returns false with a warning. `Callable()` lets go.

The Control must hold the picture. Call `view.put_in(parent)`, for example with a SubViewport that
has its own world. Then, once the Control is in the tree, `view.add_seat_view(parent, keys)` draws
the race from the opponent's car in `parent` and returns that picture's `RaceViewApi`:

```gdscript
leader.put_in(_port(0))
# later, in _ready
second = leader.add_seat_view(_port(1), keys)
```

The seat view works like this:

- It has its own scene, HUD, dashboard and camera settings. It reads the race's trackside and track
  cameras.
- It has no sound. Its only input is its camera actions: `keys` maps the plugin's own actions to
  camera keys (`"c"` next, `"d"` dashboard, `"t"` follow, and `"1"` to `"4"` the original modes).
- The race's picture steps the race. The seat view only draws.
- Its pictures go to the `seat_frame` hook in place of `race_frame`. The frame has the same keys,
  with the seat view's own camera and root. Of the other view hooks, only `camera_mode` sees the seat
  view, with `seat` 1. A plugin that draws in each view, such as a meter or the wide dashboard's
  sides, joins both `race_frame` and `seat_frame`.
- It offers the plugin cameras on its camera keys. A camera's `place` then gets the seat view's
  frame, with `seat` 1.

### `RaceViewApi`

A `RaceViewApi` is one race picture. Every call gives its failure value, with no warning, once the
picture is gone.

| Call | Does |
|---|---|
| `human_opponent() -> bool` | True when a second player drives the opponent's car, the opponent menu's own entry. It answers before the race is made too |
| `put_in(parent) -> bool` | Puts the picture in `parent`, sharing the window. False, with a warning, for no parent or a picture that has a place already |
| `add_seat_view(parent, keys) -> RaceViewApi` | The seat view described above. Null, with a warning, for a key that is not a camera key or an action that is not the plugin's. Null with no warning on a seat view, or without an opponent |
| `set_shares_window(on) -> bool` | While a picture shares the window, the replay panel lies over the picture and takes no rows of the 3D view. `put_in` and `add_seat_view` set it |
| `camera() -> Dictionary` | `{mode, plugin_camera, dashboard}`: the original mode 0 to 3, the plugin camera's id or "", and the dashboard switch. Empty before the race is made |
| `set_camera(camera) -> bool` | Sets the camera from `camera()`'s keys. A plugin camera that is missing gives way to `mode`. False, with a warning, for a mode outside 0 to 3 |
| `panel_moves_camera() -> bool` | True while the race stands still or a replay plays: then the replay panel's camera keys move the camera |
