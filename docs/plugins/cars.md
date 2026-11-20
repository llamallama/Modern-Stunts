Covers: game/modding/stunts_plugin.gd (cars, copy_car, repaint_car, recolor_car), game/modding/car_paint.gd

# Cars and paint

Cars are game files: `CAR<id>.RES` (names, menu text and the race data `simd`), `ST<id>` (the shape:
`.P3S`, or `.3SH` for a cars/ folder car) and `STDA<id>` / `STDB<id>` (the cockpit pictures). A plugin
adds a car by giving those files through its game file layer
([data-and-services.md](data-and-services.md#game-file-layers)). The car menus list it while the
plugin is on (feature `plugin_cars`). A new car does not make a sim plugin; changing an existing car's
`simd` does.

## Listing cars

`cars()` gives every car the game has now (the game folder's, the cars/ folders' and those of the
plugins loaded so far), sorted by id: `id` (four letters), `name`, `short_name`, `source` (`"game"`,
`"cars"` or `"plugin"`) and `plugin` (the id of the plugin that added it).

## Copying a car

```gdscript
# an illustration (no shipped plugin or example calls copy_car)
copy_car("COUN", "XCOU", {"name": "Countach XS", "short_name": "XCOU", "text": "From a plugin]A copy.]"})
```

`copy_car(from, to, texts)` gives the game files a new car `to` with every file `from` has (CAR, ST,
STDA, STDB, and the `.H3D` model when there is one). `texts` sets the name (`gnam`), short name
(`gsna`) and car menu text (`edes`, lines ended by `]`). It returns false, with a warning, when `from`
has no CAR or ST file, or `to` is not four letters or is already there.
`docs/plugin_examples/menus_data/` does the same by hand with `game_file`, `add_file` and `add_chunk`.

## Repainting

A car shape's primitives each have one material byte per paint job; a material is an index into the
original's colour list. `CarPaint` sorts primitives into parts:

| Part | Primitives |
|---|---|
| `paint` | Polygons whose material differs between paint jobs: the body colour |
| `trim` | Any other polygon (glass, grille, bumpers, underside) |
| `lights` | Polygons of material 0x2D: the brake lights (a light given another material no longer lights up) |
| `wheels` | Wheels: material m is the tyre, m + 1 the rim, m + 2 the hub |
| `lines`, `spheres`, `points` | The other primitive types |
| `all` | Every primitive |

```gdscript
# an illustration: which material numbers a car uses depends on its shape (CarPaint.primitives lists them)
var gold := CarPaint.add_color(Color(0.85, 0.65, 0.1), info.id)
recolor_car("XCOU", {16: gold}, "paint", 0)     # material 16 becomes gold, body only, first paint job
```

- `recolor_car(id, map, part := "paint", paint := -1)`: materials of `map` (old -> new) changed on
  the primitives of `part`, in paint job `paint` (-1 every one).
- `repaint_car(id, fn, chunks := [])`: `fn(prim) -> PackedByteArray` gives each primitive's materials
  (one per paint job, the same size; anything else leaves it). `prim` is read-only: `index`, `type`,
  `flags`, `materials`, `part`. By default every `car*` chunk (the menu's, the race's and the far
  shape) is changed, not the crash pieces.

Both return the number of primitives changed (-1 without a shape) and give the changed chunks as this
plugin's game files, above the original's. They do not reach a cars/ car's `.H3D` model.

## New colours

The game's 256 palette entries are all in use by its pictures, so a plugin cannot add a palette colour.
Instead `CarPaint.add_color(color, owner)` gives a material past the original's list (129 to 255) a
colour of its own, and `add_colors([...], owner)` several in a row (a wheel's tyre, rim and hub). The
same colours added again give the same materials. There are at most 127 new colours among all plugins;
-1 with a warning when they do not fit. They reach only the cars' 3D drawing (`ShapeMesh`: the race,
the car menus, the title), never the track, the 2D pictures or a renderer of a plugin's own that reads
the palette. A colour goes when the last plugin that added it is switched off.

## Car values in a race

To change how a car drives for a race, without changing its files, use the `car_data` filter
([simulation.md](simulation.md#car_data-and-track_point)). Either way the plugin becomes a sim plugin.
