Covers: game/modding/api/game_files_api.gd (cars, copy_car, recolor_car, add_colors), game/modding/car_paint.gd

# Cars and paint

A car is a set of game files. `<id>` is the car's four-character id.

| File | What it holds |
|---|---|
| `CAR<id>.RES` | The names, the car menu's text, and the race data `simd` |
| `ST<id>.P3S`, or the unpacked `ST<id>.3SH` | The shape |
| `STDA<id>` and `STDB<id>`, each `.PVS` or the unpacked `.VSH` | The cockpit pictures |
| `ST<id>.H3D` | Optional. Some `cars/` cars have this high-resolution model. |

To add a car, give these files with `game_files.add_file` and `game_files.add_chunk`
([data-and-services.md](data-and-services.md#game-file-layers)). The car menus list the car while
the plugin is on (feature `plugin_cars`).

A new car does not make the plugin a race plugin. A change to the `simd` of a car from the game
folder or a `cars/` folder makes a race plugin.

[`docs/plugin_examples/game_files/`](../plugin_examples/game_files/) adds a gold Countach with the
calls on this page.

## List the cars

`game_files.cars()` returns every car that the game has now, sorted by id. The list holds these
cars:

- the game folder's cars
- the `cars/` folders' cars
- the cars of the plugins loaded so far

Each entry has these keys:

| Key | Value |
|---|---|
| `id` | The four-character id |
| `name` | The `gnam` text |
| `short_name` | The `gsna` text |
| `source` | `"game"`, `"cars"`, or `"plugin"` |
| `plugin` | The id of the plugin that added the car, or `""` |

## Copy a car

```gdscript
game_files.copy_car("GOLD", "COUN", {"name": "Gold Countach", "short_name": "Gold"})
```

`copy_car(car_id, from_car_id, texts := {})` gives the game files a new car `car_id`. It copies each
of these files that `from_car_id` has: `CAR`, `ST`, `STDA`, `STDB`, and the `.H3D` model.

Both ids are four letters or digits. Lower case letters count as upper case.

The optional `texts` keys set chunks of the new `CAR<car_id>.RES`:

| Key | Chunk | Text |
|---|---|---|
| `name` | `gnam` | The car's name |
| `short_name` | `gsna` | The car's short name |
| `text` | `edes` | The car menu's text. A `]` ends each line. |

`copy_car` returns false, with a warning, in these cases:

- An id is not four letters or digits.
- The car `car_id` exists already.
- `from_car_id` has no `CAR` file or no `ST` file.

## Recolour a car

Each primitive of a car shape has one material byte per paint job. A material is an index into the
original's list of 129 colours. So materials 0 to 128 are the original's. They are below
`CarPaint.FIRST_NEW`.

### Parts

The game puts each primitive in one part. It checks the rules in this order, and the first rule that
fits gives the part:

| Part | Primitives |
|---|---|
| `wheels` | Wheels. Material m is the tyre, m + 1 is the rim, and m + 2 is the hub. |
| `lines`, `spheres`, `points` | The primitives of these types |
| `lights` | Polygons with material 0x2D in any paint job: the brake lights. A light with another material does not light up. |
| `paint` | Polygons whose material differs between paint jobs: the body colour |
| `trim` | Every other polygon: glass, grille, bumpers, and underside |

The part `all` stands for every primitive.

### recolor_car

Which material numbers a car uses depends on its shape. This snippet turns the body gold in paint
job 0, whatever its materials:

```gdscript
var colors: Array[Color] = [Color(0.85, 0.65, 0.1)]
var gold := game_files.add_colors(colors)
var to_gold := {}
for material in CarPaint.FIRST_NEW:
	to_gold[material] = gold
game_files.recolor_car("GOLD", to_gold, "paint", 0)
```

`recolor_car(car_id, map, part := "paint", paint := -1)` changes the materials in `map`, old to new.
It changes them on the primitives of `part`, in paint job `paint`. A `paint` of -1 changes every
paint job.

It changes the shape chunks `car0`, `car1` and `car2`. `car0` is the car menu's shape and `car1`
the race's. It does not change the crash pieces. It does not change a car's `.H3D` model either.

The call gives the changed chunks as this plugin's game files, above the original's. It returns the
number of primitives that it changed. It returns -1, with a warning, for an unknown part or a car
without a shape.

## Add colours

The game's pictures use all 256 palette entries, so a plugin cannot add a palette colour. Instead,
`game_files.add_colors(colors)` gives new materials their own colours. It gives one material to each
colour, with consecutive numbers. A wheel's tyre, rim, and hub need such a row, for example. It returns the first new material. New
materials are 129 to 255, after the original's list.

- The same colours added again return the same materials.
- All plugins together can add at most 127 colours. A call returns -1 with a warning when its
  colours do not fit or its array is empty.
- A new colour shows only in the cars' 3D drawing. That drawing is in the race, the car menus, and
  the title. The colour does not show on the track, in the 2D pictures, or in a plugin's own
  renderer that reads the palette.
- A colour goes when the last plugin that added it is switched off.

## Change car values for one race

To change how a car drives in a race without a change to its files, use the `car_data` filter
([simulation.md](simulation.md#the-car_data-filter)). A filter that changes the values makes the
plugin a race plugin.
