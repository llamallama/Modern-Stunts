Covers: game/modding/stunts_plugin.gd (cars, copy_car, repaint_car, recolor_car), game/modding/car_paint.gd

# Cars and paint

A car is a set of game files:

- `CAR<id>.RES`: the names, the car menu's text and the race data `simd`.
- `ST<id>.P3S`, or the unpacked `ST<id>.3SH`: the shape.
- `STDA<id>` and `STDB<id>` (`.PVS`, or the unpacked `.VSH`): the cockpit pictures.

To add a car, give these files through the plugin's game file layer
([data-and-services.md](data-and-services.md#game-file-layers)). The car menus list the car while
the plugin is on (feature `plugin_cars`). A new car does not make the plugin a sim plugin. A change
to the `simd` of an existing car does.

## List the cars

`cars()` returns every car the game has now, sorted by id. The list holds the game folder's cars,
the `cars/` folders' cars and the cars of the plugins loaded so far. Each entry has these keys:

| Key | Value |
|---|---|
| `id` | The four-letter id |
| `name` | The `gnam` text |
| `short_name` | The `gsna` text |
| `source` | `"game"`, `"cars"` or `"plugin"` |
| `plugin` | The id of the plugin that added the car, or `""` |

## Copy a car

No shipped plugin or example calls `copy_car`. The plugin test (`game/tools/test_plugins.gd`) runs
it, and the repaint calls below:

```gdscript
copy_car("COUN", "XCOU", {"name": "Countach XS", "short_name": "XCOU", "text": "From a plugin]A copy.]"})
```

`copy_car(from, to, texts := {})` gives the game files a new car `to` with every file that `from`
has: `CAR`, `ST`, `STDA`, `STDB`, and the `.H3D` model when there is one. The optional `texts`
keys set chunks of the new `CAR<to>.RES`:

- `name` sets `gnam`.
- `short_name` sets `gsna`.
- `text` sets `edes`, the car menu's text. A `]` ends each line.

`copy_car` returns false, with a warning, in these cases:

- `from` or `to` is not four letters long.
- The car `to` exists already.
- `from` has no `CAR` file or no `ST` file.

`docs/plugin_examples/menus_data/` copies a car without `copy_car`, using `game_file`,
`add_file` and `add_chunk`.

## Repaint a car

Each primitive of a car shape has one material byte per paint job. A material is an index into the
original's list of 129 colours, so materials 0 to 128 are the original's. `CarPaint` puts each
primitive in one part. It checks the rules in this order:

| Part | Primitives |
|---|---|
| `wheels` | Wheels. Material m is the tyre, m + 1 the rim and m + 2 the hub. |
| `lines`, `spheres`, `points` | The primitives of these types |
| `lights` | Polygons with material 0x2D in a paint job: the brake lights. A light with another material does not light up. |
| `paint` | Polygons whose material differs between paint jobs: the body colour |
| `trim` | Every other polygon: glass, grille, bumpers and underside |
| `all` | Every primitive |

`CarPaint.primitives(bytes)` lists the primitives of a shape chunk with their materials and parts.
Which material numbers a car uses depends on its shape. This snippet shows the calls:

```gdscript
var gold := CarPaint.add_color(Color(0.85, 0.65, 0.1), info.id)
recolor_car("XCOU", {16: gold}, "paint", 0)  # material 16 becomes gold, on the body, in paint job 0
```

- `recolor_car(id, map, part := "paint", paint := -1)` changes the materials in `map` (old to new)
  on the primitives of `part`, in paint job `paint`. A `paint` of -1 changes every paint job.
- `repaint_car(id, fn, chunks := PackedStringArray())` calls `fn(prim) -> PackedByteArray` for each
  primitive. The result is the primitive's new materials, one per paint job. A result of another
  size or type leaves the primitive unchanged. `prim` is read-only and has `index`, `type`,
  `flags`, `materials` and `part`. With no `chunks`, the call changes every chunk whose name starts
  with `car`: the menu's shape, the race's shape and the far shape. It does not change the crash
  pieces.

Both calls return the number of primitives they changed, or -1 when the car has no shape. They give
the changed chunks as this plugin's game files, above the original's. They do not change the `.H3D`
model of a `cars/` car.

## Add a colour

The game's 256 palette entries are all in use by its pictures, so a plugin cannot add a palette
colour. Instead, `CarPaint.add_color(color, owner := "")` gives a new material its own colour.
New materials are 129 to 255, after the original's list. `CarPaint.add_colors(colors, owner := "")`
gives several materials in a row, for example a wheel's tyre, rim and hub, and returns the first.
The default `owner` is the plugin whose code runs now.

- The same colours added again return the same materials.
- All plugins together can add at most 127 colours. A call that does not fit returns -1 with a
  warning.
- A new colour shows only in the cars' 3D drawing (`ShapeMesh`): in the race, the car menus and the
  title. It does not show on the track, in the 2D pictures, or in a plugin's own renderer that
  reads the palette.
- A colour goes when the last plugin that added it is switched off.

## Change car values for one race

To change how a car drives in a race without a change to its files, use the `car_data` filter
([simulation.md](simulation.md)). The filter also makes the plugin a sim plugin.
