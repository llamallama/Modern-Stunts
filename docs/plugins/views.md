Covers: game/modding/view_registry.gd, game/view/plugin_views.gd, game/view/drive_camera.gd, game/view/track_scenery.gd (tile_drawings), game/track_view.gd (add_seat_view, seats, halted), game/view/race_lighting.gd, game/view/car_view.gd, game/view/drawing_shading.gd, game/view/sky_view.gd (ground shading), game/sim/dashboard.gd (wheel_centre), game/sim/camera_rig.gd (dashboard_on), game/view/hud.gd (dash_sprite), game/sim/track_map.gd (path), game/sim/car_sim.gd (path_piece, next_path_piece, arrow, going_back, respawn_tick)

# Views, cameras and the HUD

Nothing on this page can change a race or a replay. The picture is drawn outside the simulation. A
plugin with only the `view` layer keeps its races in the high score tables and writes no replay
sidecar.

The API has two parts:

- `game.views` (`ViewRegistry`) holds tables that you fill in `_plugin_loaded` or `_menus_ready`,
  before the first race. Each race reads them when it is made. They say which classes draw the sky,
  the HUD, the cars and the track. They also hold the models per track element, the plugin cameras,
  the post-process passes, the sharper pictures and the race container.
- `PluginViews` exists once per race view. It holds your 3D nodes and 2D overlays, and it makes each
  picture's read-only `frame` for the `race_frame` hook and for plugin cameras.

Pass `info.id` as the owner to every `game.views` call ([lifecycle.md](lifecycle.md)).
`docs/plugin_examples/views_and_sound/` uses most of this page. Its snippets below use
`var views := game.views`.

## Layers of the picture

From back to front, the picture has these layers:

1. The sky, on CanvasLayer -1, behind the 3D scene.
2. The 3D scene: the track, the cars and the plugin nodes under `root`, sorted by depth.
3. The race's HUD, on CanvasLayer 0.
4. The plugin overlays, above the HUD, sorted by order.
5. The menus and the replay panel, on CanvasLayer 1.
6. The post-process passes, on CanvasLayer 100.

## Replacing or wrapping what draws the race

Entries make the race's picture: `sky_view`, `hud`, `dashboard`, `track_scenery`, `car_view`,
`debris_view`, `track_mesh`, `shape_mesh` and `lighting`. [view-entries.md](view-entries.md) lists
each entry's base class and arguments.

`game.views.replace(entry, make, info.id)` puts `make` in the entry's place. `make` gets the entry's
arguments and then the Callable that it replaces. It can return an object of its own, or call the
Callable and change the result. The result must be the entry's base class or a subclass of it.
Anything else logs a warning, and the race uses the game's own object. Only `dashboard` may return
null, for no dashboard.

This wrap is from `game/plugins/split_screen/main.gd`:

```gdscript
game.views.replace("hud", func(view: TrackView, base: Callable) -> Hud:
	var hud: Hud = base.call(view)
	hud.finish_at_once = view.human_opponent()
	return hud, info.id)
```

These replacements are from the views example:

```gdscript
views.replace("lighting", func(_view: TrackView, _previous: Callable) -> RaceLighting: return Lighting.new(), info.id)
views.replace("car_view", func(_view: TrackView, _index: int, _previous: Callable) -> CarView: return BoxCar.new(self, glb), info.id)
```

Several plugins can replace the same entry. In load order, each one wraps the one before it. When a
plugin is switched off, the entry is built again from the game's own, with the other plugins' wraps.

The game runs each `make`, model `make`, camera `place` and race container `make` as the code of
the plugin that registered it. So what such a callable registers belongs to that plugin
([lifecycle.md](lifecycle.md#ownership)).

### Notes per entry

- `lighting` (`RaceLighting`): override `environment(view)` to return your own Environment. Make
  `own_sky()` return true to leave out the original's horizon. Override `finish(view, world_env)` to
  add lights after the scene is built. The game's drawings are unshaded, so your lights reach only
  your own materials. To light the game's drawings, give them materials with
  `RaceLighting.each_mesh(root, fn)`. The meshes change while the race runs, so only
  `material_overlay` and `material_override` last. Both lose `TrackMesh`'s shader culling of sectors,
  one-sided faces and z-bias children.
- `car_view` (`CarView`): your class calls `super.setup(...)`. That call sets `shape` and `node`, the
  MeshInstance3D that the race places and hides. After it, you can clear `node.mesh` and add your own
  model under `node`. `update_wheels(sim, camera)` runs for each picture.
- `track_mesh` and `shape_mesh`: the two renderers. They also draw the 3D in the menus: the car menus'
  car, the track menu's preview and the title's shapes. To change one, replace the whole entry with a
  class of your own. To change only the colours, use a shading stage
  ([Shading the race's drawings](#shading-the-races-drawings)).
- `dashboard`: `set_dashboard_base(make)` (feature `dashboard_base`) makes the game build a subclass
  of `Dashboard`. `make()` returns a new instance, which the game fills with the car's pictures, as
  `Dashboard.load_for(..., into)` does. One plugin holds the base at a time, and `game/plugins/boost/`
  uses it for a rev needle that pegs. To wrap the entry instead, use `replace`.
- `views.set_dashboard_place(make)` (feature `dashboard_place`) places the dashboard picture.
  `make(view_size)` returns its Rect2 in the view for each picture, in place of the original's
  320x200 centred at 4:3 (`ViewRegistry.original_rect`). One plugin holds it at a time, and
  `game/plugins/wide_dash/` uses it to stretch the dashboard to the window's width.
- `hud` (`Hud`): set `finish_at_once` to true to stop each car's timer at its own finish. The
  original stops the timers only when the race is over. `game/plugins/split_screen/` sets it for a
  second player's race.

## Models per track element or terrain

```gdscript
views.set_element_model(0x97, _palm, info.id)   # every palm tree
views.set_terrain_model(1, _lake, info.id)      # every lake tile
```

`make(info) -> Node3D` draws those tiles in place of the original's drawing. Every other id keeps the
original's drawing. If `make` returns something that is not a Node3D, the game logs a warning and
draws the original.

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

A plugin piece's own model is `set_piece_model("<plugin>/<piece>", make)`. `add_piece`'s `model` key
sets it. To wrap it in a renderer, get the current Callable with `piece_model_of(key)`.

The last model set for an id is drawn. When its plugin is switched off, the one set before it comes
back.

## Plugin cameras

```gdscript
views.add_camera({"id": "views_and_sound.helicopter", "label": "Helicopter", "like": 2, "place": _helicopter}, info.id)

func _helicopter(frame: Dictionary) -> Transform3D:
	var car: Transform3D = frame["cars"][frame["followed"]]["transform"]
	var at := car.origin
	var eye := at + car.basis.z * 6.0 + Vector3(0, 14, 0)
	return Transform3D(Basis.looking_at(at - eye, Vector3.UP), eye)
```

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
views.add_camera({"id": "chase_cam.near", "label": "Near", "replaces": 1, "replays": false, "dashboard": false, "place": _near}, info.id)
```

`place(frame)` returns the camera's pose for each picture. Its `frame` is made fresh, with the cars
already placed. A `place` that returns null keeps the pose of the mode `like`. The game reads the mode in many places: the sound, the replay panel, the cockpit's
car hiding and the idle demo. In all of them a plugin camera acts as the original mode `like` (0 to 3,
default 2). So nothing that the game keeps or records ever holds a plugin camera.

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
material.shader = shader               # a canvas_item shader reading hint_screen_texture
views.add_pass("views_and_sound.vignette", material, 0, info.id)
game.views.add_pass(BLUR_PASS, _blur, 0, info.id, ViewRegistry.SCOPE_RACE)   # boost: races only
```

Each pass is a full-screen ColorRect with your material. It draws over the final picture: the race,
the overlays and the menus. The lowest order draws first, and equal orders draw in the order added.
An id that you add again replaces its pass. `remove_pass(id)` takes a pass out. With no pass, the
game makes no layer at all.

`scope` says when the pass shows:

| Scope | Shows |
|---|---|
| `SCOPE_BOTH` (default) | Always |
| `SCOPE_RACE` | While a race's picture is on screen: a drive, the replay panel or the demo |
| `SCOPE_MENUS` | At all other times |

`set_pass_scope(id, scope)` changes it. An unknown scope logs a warning and acts as `SCOPE_BOTH`.

The game sets these uniforms when the window's size changes. Declare the ones that you read.

| Uniform | Value |
|---|---|
| `original_size` | vec2 (320, 200) |
| `window_scale` | Window pixels per original pixel, across and down |
| `original_rect` | vec4: where the 320x200 picture lies in the window |

## Sharper pictures

`views.set_picture(original_bytes, image, info.id)` draws a 2D shape of the game files from `image`
instead. Examples are a menu picture or a horizon strip. The game finds the shape by its chunk's
bytes, so pass the original's bytes.

The image must be the shape scaled by a whole number, the same across and down. Any other size logs a
warning and is not used. The image keeps its own colours. Where the shape is transparent, the image
is transparent too.

## The race's scene, frames and overlays

`race_scene` (call) runs once, after a race's scene is built. It gets a read-only Dictionary:

| Key | Value |
|---|---|
| `root` | A Node3D for your 3D nodes |
| `camera` | The race's Camera3D |
| `overlay` | `Callable(order) -> Control`: a full-screen Control |
| `cars` | How many cars race |

`race_frame` (call) runs after each picture of the race is drawn. It gets the `frame`:

```gdscript
func _race_scene(scene: Dictionary) -> void:
	_speed_label = Label.new()
	(scene["overlay"] as Callable).call(5).add_child(_speed_label)

func _race_frame(frame: Dictionary) -> void:
	var car: Dictionary = frame["cars"][frame["followed"]]
	_speed_label.text = "%d mph  gear %d" % [int(car["mph"]), car["gear"]]
```

`overlay(order)` gives one Control per order. Each lies above the HUD and below the menus, and a
lower order lies further back. The game makes the Control the first time you ask for it. `root()` is
made the first time you ask for it too, so a race whose plugins ask for neither has no plugin nodes.
Both belong to the race view and go when it goes.

### The frame

The frame is read-only (`PluginViews.frame`). It has these keys:

| Key | Value |
|---|---|
| `alpha` | 0 to 1: how far the picture is from the last tick to the next |
| `tick` | The race's tick (`state.game_frame`) |
| `fps` | Ticks per second |
| `time` | The race's clock at this picture, in seconds: (`tick` - 1 + `alpha`) / `fps`. See below |
| `replaying`, `demo` | True while a replay or the idle demo plays |
| `seat` | 0 for the race's view, 1 for a seat view |
| `followed` | The car that the cameras follow: 0 the player, 1 the opponent |
| `camera` | The live Camera3D, placed after the cameras ran |
| `camera_mode` | The original mode 0 to 3. For a plugin camera, its `like` |
| `plugin_camera` | The plugin camera's id, or "" |
| `dashboard` | True when the dashboard shows |
| `dashboard_picture` | The dashboard's 320x200 Image, null without a dashboard. Its red channel times 255 is a `palette` index, and alpha 0 is see-through. Read it; don't change it |
| `gear_box` | True while the gear box is drawn over `dashboard_picture` |
| `root`, `overlay` | As in `race_scene` |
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
| `entities`, `attachments` | Read-only copies of the sim's entities and of each car's attachments, with their nodes ([simulation.md](simulation.md#entities-and-attachments)). Empty without sim plugins |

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
| `respawned` | The tick of the car's last respawn (`CarSim.respawn`), -1 for none |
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
point. You can also move them for this picture only, because the next picture places them again. To move
the camera, use the `camera_offset` hook, which also keeps the field of view right.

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

A multi-tile element answers on each tile it covers. The array is empty for a tile without an element
and for an element that a plugin's model replaces. To draw over a road, build a mesh and put it under
`frame["root"]` with `node.transform` of the drawing. `game/plugins/path_indicator/` does this.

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
set_shading({"code": code, "ground": true})   # feature "drawing_shading"
remove_shading()
```

One plugin holds the stage at a time. While another plugin holds it, `set_shading` logs a warning
and returns false. When the plugin is switched off, the game removes its stage, and the drawings
get their own colours back at once.

`code` must define two functions:

| Function | Returns |
|---|---|
| `vec3 stage_shade(vec3 colour, vec3 world, vec3 facing)` | The colour to draw. `colour` is the drawing's palette colour, `world` is the point in the scene, and `facing` is the face's normal on the camera's side. `facing` is zero for spheres and lines |
| `vec3 stage_depth(vec3 world)` | The colour that a drawing writes for a depth camera |

`code` can declare `global uniform`s. Add them with `RenderingServer.global_shader_parameter_add`
before you call `set_shading`, and remove them after you call `remove_shading`.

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

### The car menu

The car menu's turning car takes the stage as view 2. Its drawing is on `LAYER_CAR`. The
`car_menu_frame` call hook runs for each picture of the car. It gets a read-only Dictionary with
these keys:

| Key | Value |
|---|---|
| `root` | A Node3D in the car's own world for your nodes, such as a depth camera's SubViewport |
| `camera` | The car menu's Camera3D |
| `car` | The turning car's Node3D, with its body, wheels and lines below it |
| `overlay` | A Control over the car's picture and behind the car, to draw on the menu's picture |
| `seat` | `ViewRegistry.MENU_VIEW` |
| `palette` | The game's 256 colours |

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

To make a depth camera, put it in a SubViewport that shares the view's `World3D`. Set its
`cull_mask` to `LAYER_DEPTH` and the layers it draws. Plugin nodes and models use their own
materials. They neither take the stage nor write its depth, so leave layer 1 out.

Godot's Compatibility renderer converts every colour that a 3D shader writes. In each 8-bit
channel, codes 1 to 55 come back changed, and codes 0 and 56 to 255 come back exact. Store depth
only in codes 56 to 255.

## Race containers and seat views

A plugin can put the race's view into a Control of its own. It can also add a second view of the
same race, from the opponent's car. `game/plugins/split_screen/` does both, in `main.gd` and
`split_view.gd`:

```gdscript
set_race_container(_contain)            # feature "race_container"

func _contain(view: TrackView) -> Control:
	_split = null
	if not view.human_opponent():
		return null
	var keys := {}
	for action: String in CAMERA:
		keys[action] = CAMERA[action]["code"]
	var split: Control = (load(path("split_view.gd")) as GDScript).new(view, keys)
	_split = weakref(split)
	return split
```

The game calls `make(view)` as each race's view goes into the window. Return a Control to put in the
view's place. The Control must hold the view, for example in a SubViewport with its own world. Return
null to put the view in the window alone. One plugin holds the container at a time.

The race is not made yet when `make(view)` runs. `view.human_opponent()` says whether a second
player drives the opponent's car, which is the opponent menu's own entry. Once the race is made,
`view.race.human_opponent` says the same.

Inside the container, after the view is in the tree and its race is made, call
`view.add_seat_view(1, keys, parent)`. It makes a second `TrackView` of the same race, from the
opponent's car. It returns null when the race has no opponent. The seat view works like this:

- It has its own scene, HUD, dashboard and camera settings (`rig`). It reads the race's trackside and
  track cameras.
- It has no sound. Its only input is its camera actions: `keys` maps plugin actions to
  `DriveCamera.key` codes (`"c"`, `"d"`, `"t"` and `"1"` to `"4"`).
- The race's view (the seat view's `leader`) steps the race. The seat view (`seat` 1) only draws.
- Its pictures go to the `seat_frame` hook in place of `race_frame`. The frame has the same keys,
  with the seat view's own camera, root and overlay. Of the other view hooks, only `camera_mode` sees
  the seat view, with `seat` 1. A plugin that draws in each view, such as a meter or the wide
  dashboard's sides, joins both `race_frame` and `seat_frame`.
- It offers the plugin cameras on its camera keys. A camera's `place` then gets the seat view's
  frame, with `seat` 1.
- For what a view shows, view code reads `followed()`, `following_other()` and `rig` on the view.

Set `view.shares_window = true` on a race view that shares the window. The replay panel then lies over
the pictures and takes no rows of the 3D view. `add_seat_view` sets it on the seat view.

## Other public members of a view

- `view.halted` is true after the race was left for a menu. Nothing runs then, and the last picture
  stays.
- `view.drive_camera.apply_view()` sets the camera's projection again after the camera mode changed.
- `view.drive_camera.plugin_camera_id()` gives the id of the plugin camera that shows, or `""`.
  `plugin_camera_index(id)` gives the index of an available plugin camera, or -1.
- `view.rig.dashboard_on` is the dashboard switch that D flips in the original's camera modes.
- `view.hud.dash_sprite()` gives the dashboard's `TextureRect`, null without a dashboard. A plugin
  may move or stretch it after the HUD's update.
