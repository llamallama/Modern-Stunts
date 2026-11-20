Covers: game/modding/view_registry.gd, game/view/plugin_views.gd, game/track_view.gd (add_seat_view, seats), game/view/race_lighting.gd, game/view/car_view.gd

# Views, cameras and the HUD

Everything about the picture lives outside the simulation: nothing on this page can change a race or
a replay. A view-only plugin (layers `view`) keeps its races in the high score tables and needs no
replay sidecar.

There are two sides:

- `game.views` (`ViewRegistry`): tables a plugin fills in `_plugin_loaded` or `_menus_ready`, before
  the first race. Each race reads them when it is made: which classes draw the sky, the HUD, the
  cars and the track, models per track element, plugin cameras, post-process passes, sharper
  pictures, the race container.
- `PluginViews`, one per race view: the plugin's 3D nodes and 2D overlays, and each picture's
  read-only `frame` for the `race_frame` hook and plugin cameras.

Pass `info.id` as the owner to every `game.views` call ([lifecycle.md](lifecycle.md#ownership)).
`docs/plugin_examples/views_and_sound/` uses nearly all of this page.

## Layers of the picture

Back to front: the sky (CanvasLayer -1, behind the 3D scene); the 3D scene (track, cars and plugin
nodes under `root`, by depth); the race's HUD (CanvasLayer 0); the plugins' overlays (above the HUD,
by order); the menus and the replay panel (CanvasLayer 1); the post-process passes (CanvasLayer 100).

## Replacing or wrapping what draws the race

The race's picture is made by entries ([view-entries.md](view-entries.md)): `sky_view`, `hud`,
`dashboard`, `track_scenery`, `car_view`, `debris_view`, `track_mesh`, `shape_mesh`, `lighting`.
`game.views.replace(entry, make, info.id)` puts `make` in an entry's place. `make` gets the entry's
arguments and, last, the Callable it replaced, so it can return its own object or make the default
and change it. What it returns must be the entry's base class or extend it; anything else warns and
the game's own is used (a `dashboard` may be null: no dashboard).

Wrapping, from `game/plugins/split_screen/main.gd`:

```gdscript
game.views.replace("hud", func(view: TrackView, base: Callable) -> Hud:
	var hud: Hud = base.call(view)
	hud.finish_at_once = view.launch_flags.has("human-opponent") and view.launch_flags.has("opponent")
	return hud, info.id)
```

Replacing, from the views example:

```gdscript
views.replace("lighting", func(_view: TrackView, _previous: Callable) -> RaceLighting: return Lighting.new(), info.id)
views.replace("car_view", func(_view: TrackView, _index: int, _previous: Callable) -> CarView: return BoxCar.new(self, glb), info.id)
```

Several plugins can replace the same entry: each later one wraps the one before (load order). Switched
off, a plugin's layer goes and the entry is rebuilt from the game's with the other plugins' wraps.

Notes per entry:

- `lighting` (`RaceLighting`): override `environment(view)` for an Environment of your own (with
  `own_sky()` true to leave the original's horizon out) and `finish(view, world_env)` to add lights
  once the scene is built. The game's drawings are unshaded; lights reach only your own materials
  unless you give the drawings other materials (`each_mesh`).
- `car_view` (`CarView`): a plugin's class calls `super.setup(...)`, which sets `node` (the
  MeshInstance3D the race places and hides) and `shape`; it may then clear `node.mesh` and hang its own
  model under `node`. `update_wheels(sim, camera)` runs each picture.
- `track_mesh` and `shape_mesh` are the two renderers. They also draw the menus' 3D (the car menus'
  car, the track menu's preview, the title's shapes). A plugin swaps the whole entry for a class of
  its own; `TrackMesh` and `ShapeMesh` themselves are never changed.
- `dashboard`: `game/plugins/boost/` wraps it to return a subclass with the made dashboard's variables
  copied.

## Models per track element or terrain

```gdscript
views.set_element_model(0x97, _palm, info.id)   # every palm tree
views.set_terrain_model(1, _lake, info.id)      # every lake tile
```

`make(info) -> Node3D` replaces the original's drawing on those tiles; every other id keeps it. The
node is placed where the original's shape sits and turned as it (`ShapeMesh.SCALE`: 0.01 per original
unit, a tile 10.24). `info` is read-only: `id`, `track_id`, `terrain`, `col`, `row` (from the south),
`rotation` (1/1024 turns, to the left), `height`, `position`, `span`; on a plugin piece's tiles also
`plugin`, `piece` and `stand_in`. A plugin piece's own model is `set_piece_model("<plugin>/<piece>", make)`
(what `add_piece`'s `model` sets); a renderer can wrap it through `piece_model_of`. The last model set
for an id is drawn; an earlier one comes back when the last one's plugin is switched off.

## Plugin cameras

```gdscript
views.add_camera({"id": "views_and_sound.helicopter", "label": "Helicopter", "like": 2, "place": _helicopter}, info.id)

func _helicopter(frame: Dictionary) -> Transform3D:
	var car: Transform3D = frame["cars"][frame["followed"]]["transform"]
	var at := car.origin
	var eye := at + car.basis.z * 6.0 + Vector3(0, 14, 0)
	return Transform3D(Basis.looking_at(at - eye, Vector3.UP), eye)
```

Plugin cameras come after the original's four on the camera key (C) and the replay panel's camera
button: 0, 1, 2, 3, then the plugin cameras in the order added, then 0 again. `place(frame)` returns
the camera's pose for each picture (the frame is made before the rest of the picture is updated). A
plugin camera acts as the original mode `like` (0-3, default 2) everywhere the game reads the mode
(sound, replay panel, the cockpit's car hiding, the idle demo), so nothing kept or recorded ever holds
a plugin camera.

The `camera_mode` FILTER hook (`func _camera_mode(mode: int, seat: int) -> int`) sees each of the
original's modes about to be set on a view (seat 0 the race's view, 1 a seat view) and may return
another of the four. `camera_changed` (CALL) tells when a picture's mode, plugin camera, followed car
or dashboard differs from the picture before.

## Post-process passes

```gdscript
var material := ShaderMaterial.new()
material.shader = shader               # a canvas_item shader reading hint_screen_texture
views.add_pass("views_and_sound.vignette", material, 0, info.id)
game.views.add_pass(BLUR_PASS, _blur, 0, info.id, ViewRegistry.SCOPE_RACE)   # boost: races only
```

Each pass is a full-screen ColorRect with the material, drawn over the final picture (race, overlays
and menus), lowest order first. `scope` is `SCOPE_BOTH` (default), `SCOPE_RACE` (while a race's
picture is on screen: drive, replay panel, demo) or `SCOPE_MENUS`; `set_pass_scope` changes it and
`remove_pass(id)` takes it out. An id added again replaces the pass. The material gets the uniforms
`original_size` (vec2 320, 200), `window_scale` (window pixels per original pixel, across and down) and
`original_rect` (vec4: where the 320x200 picture lies in the window), set when the window's size
changes; declare those you read. With no pass there is no layer at all.

## Sharper pictures

`views.set_picture(original_bytes, image, info.id)` draws a 2D shape of the game files (a menu
picture, a horizon strip) from `image` instead. The shape is matched by its chunk's own bytes (pass
the original's). The image must be the shape at a whole number of times its size, the same across and
down (anything else warns and is left out); it is drawn in its own colours, and stays transparent
where the shape is.

## The race's scene, frames and overlays

`race_scene` (CALL) runs once a race's scene is built, with a read-only Dictionary: `root` (a Node3D
for the plugin's 3D nodes), `camera`, `overlay` (a Callable(order) giving a full-screen Control) and
`cars` (how many). `race_frame` (CALL) runs after each picture of the race is drawn, with the
`frame`:

```gdscript
func _race_scene(scene: Dictionary) -> void:
	_speed_label = Label.new()
	(scene["overlay"] as Callable).call(5).add_child(_speed_label)

func _race_frame(frame: Dictionary) -> void:
	var car: Dictionary = frame["cars"][frame["followed"]]
	_speed_label.text = "%d mph  gear %d" % [int(car["mph"]), car["gear"]]
```

`overlay(order)` gives one Control per order, made when first asked for, above the HUD and below the
menus; lower orders are further back. `root()` is made when first asked for too: a race whose plugins
ask for neither has no plugin nodes at all. Both belong to the race view and go with it.

The frame (read-only; `PluginViews.frame`):

| Key | What |
|---|---|
| `alpha` | 0-1, how far the picture is from the last tick to the next |
| `tick`, `fps` | The race's tick (`state.game_frame`) and ticks per second |
| `time` | The race's clock at this picture in seconds, never the wall clock: it stands while the race stands and goes back with a replay's jump |
| `replaying`, `demo` | A replay or the idle demo plays |
| `seat` | 0 the race's view, 1 a seat view |
| `followed` | The car the cameras follow (0 the player, 1 the opponent) |
| `camera`, `camera_mode`, `plugin_camera`, `dashboard` | The live Camera3D, the original mode (a plugin camera's `like`), the plugin camera's id or "", the dashboard shown |
| `root`, `overlay` | As in `race_scene` |
| `cars` | One read-only Dictionary per car, player first: `node`, `transform`, `body` (original units and axes), `heading` (radians), `speed` (256 per mph), `mph`, `rpm`, `gear`, `steering` (+-240), `wheel_angle`, `crash` (0 running, 1 crashed, 2 in water), `braking`, `on_ground`, `drawn`, `wheels` (the four wheel centres in the scene, front first), `wheel_contacts`, `wheel_radius`, `rear`, `front` |
| `steering_wheel` | The cockpit's wheel on screen (window pixels: `centre`, `hub`, `mark`, `radius`, `shown`, `original`), {} without a dashboard |
| `entities`, `attachments` | Read-only copies of the sim's entities and each car's attachments with their nodes ([simulation.md](simulation.md#entities-and-attachments)); empty without sim plugins |

The camera and the cars' nodes are live: a plugin may read them (unproject a point) or move them for
this picture only (the next picture places them again), as `game/plugins/boost/` shakes the camera.

`race_pause` (the race stands still or moves again: `paused`, `tick`, `replaying`) and `replay_jump`
(the replay panel put the race at another tick: `from`, `to`, `restart`) are CALL notifications for
view code that keeps its own time or state.

## Race containers and seat views

A plugin can put the race's view into a Control of its own, and add a second view of the same race
from the opponent's car. `game/plugins/split_screen/` does both (`main.gd`, `split_view.gd`).

```gdscript
set_race_container(_contain)            # feature "race_container"

func _contain(view: TrackView) -> Control:
	if not view.launch_flags.has("human-opponent") or not view.launch_flags.has("opponent"):
		return null                     # this race alone in the window
	return (load(path("split_view.gd")) as GDScript).new(view, "columns", keys)
```

`make(view)` is called as each race's view goes into the window. It returns a Control, which goes in
the view's place and must hold the view (in a SubViewport with a world of its own, say), or null to
leave the view alone in the window. One plugin holds the container at a time.

Inside the container, once the view is in the tree with its race made,
`view.add_seat_view(1, keys, parent)` makes a second `TrackView` of the same race from the opponent's
car (null without an opponent):

- It has its own scene, HUD, dashboard and camera settings (`rig`), and reads the race's trackside and
  track cameras. It has no sound and no input but its camera actions: `keys` maps plugin actions to
  `DriveCamera.key` codes (`"c"`, `"d"`, `"t"`, `"1"`-`"4"`).
- The race's view (its `leader`) steps the race; the seat view only draws (`seat` 1).
- Its pictures go to the `seat_frame` hook instead of `race_frame`, with the same frame keys and its
  own camera, root and overlay. Of the other hooks only `camera_mode` sees it (with seat 1). Plugins
  that draw per view (a meter, the wide dashboard's sides) join both `race_frame` and `seat_frame`.
- View code reads `followed()`, `following_other()` and `rig` on the view for what it shows.

Set `view.shares_window = true` on a view that shares the window, so the replay panel lies over the
pictures rather than taking rows of the 3D view.
