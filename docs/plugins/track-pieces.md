Covers: game/modding/api/race_api.gd (add_piece), game/modding/track_registry.gd, game/sim/piece_map.gd, docs/formats.md (.TRX)

# Track pieces

A plugin can add track pieces to the editor with `race.add_piece`. A plugin that adds one is a
track plugin. List the `track_pieces` feature in `requires` and `track` in `layers`
([plugin-cfg.md](plugin-cfg.md)).

## Stand-ins

The original's track file has no room for new element ids. So each plugin piece stands on an
original piece with the same footprint, its stand-in.

| File | What it holds |
|---|---|
| `.TRK` | The stand-in. DOS Stunts opens the track with the stand-in roads. |
| `.TRX` | Beside the `.TRK`: the plugin, its version, the piece, its anchor tile, and the values of the plugin's race options ([formats.md](../formats.md)). |

The game reads a `.TRK` without a `.TRX` exactly as the original does. The game leaves out a piece whose anchor tile
no longer holds its stand-in.

The race's ported code always runs on the stand-in. The stand-in sets everything that the race's logic
reads from the track:

| What | Detail |
|---|---|
| The footprint | One tile, two tiles (the loop and the vertical corkscrew), or 2x2 |
| The editor's terrain rules | As for the stand-in |
| The path | The track check, the penalty pieces, and the start. The road's exits are the stand-in's |
| The computer opponent's route | As on the stand-in |

A piece changes the results through callables. Pick a stand-in whose exits match the piece's road.

## Add a piece

Call `race.add_piece` in `_plugin_loaded`, outside a race:

```gdscript
var icon := files.load_sprite("ice_road.png")
race.add_piece("ice_road", {"stand_in": 0x04, "label": "Ice Road", "icon": icon, "model": _model, "point": _icy})
race.add_piece("icy_turn", {"stand_in": 0x0A, "label": "Icy Large Turn", "point": _icy, "path": _forgiving})
```

`race.add_piece(piece_id, spec)` returns false, with a warning, in these cases:

- The id is empty, or the plugin used it already.
- The original's editor does not place the stand-in.
- A race is on.

The id is the plugin's own, so two plugins can use the same one.

### Spec keys

| Key | Meaning |
|---|---|
| `stand_in` | Required. The original element that the `.TRK` holds. It must be one of the pieces that the original's editor offers (TEDIT.PRE's `pbox`). |
| `label` | The editor's name for the piece. Default: the id. |
| `category` | 1 to 10: the editor category whose plugin page lists the piece. Default: the stand-in's category. |
| `icon` | A `StuntsSprite` (from `files.load_sprite`) or an `Image`: the editor's picture, drawn over the tile's terrain. It has 16 pixels a tile and is transparent where the terrain shows. Default: the stand-in's icon. |
| `model` | `Callable(info) -> Node3D`: the race's drawing in place of the stand-in's ([views.md](views.md)). |
| `point` | `Callable(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i, tile: Dictionary)`: changes each probe result on the piece's tiles in place. A probe result has the surface, plane, terrain height, and walls. |
| `path` | `Callable(found: Dictionary, tile: Dictionary)`: changes detect_penalty's result on the piece's tiles in place. It runs for the player's car and for a second player's car. `found` has `found`, `piece`, and `counter`. A counter above 3 can add a penalty of counter * 3 seconds (`TrackGuide.tail`). |
| `solids` | `Callable(objects: Array[Vector3i], at: Vector2i, tile: Dictionary)`: changes the solid objects near the car on tile `at` in place. `at` is one of the piece's tiles. The callable can add, move, or take out objects. |

### The tile Dictionary

`tile` is read-only and has these keys.

| Key | Value |
|---|---|
| `plugin` | The plugin's id |
| `piece` | The piece's id |
| `stand_in` | The stand-in's element id |
| `col`, `row` | The anchor tile, with row 0 the southmost. A piece of more than one tile anchors on its north-west tile |
| `span` | The stand-in's tile span flag (`TrackObjects.TABLE`): 1 two rows, 2 two columns, 3 both |
| `center` | The x and z of the footprint's middle, in world units |

### Callables in the tick

`point`, `path`, and `solids` run in the race's fixed tick. They follow the simulation's rules
([simulation.md](simulation.md#the-rules)): integers only, and no clock. They are not race code.
Each one is a function of its own arguments and gets no `sim`.

```gdscript
func _icy(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i, _tile: Dictionary) -> void:
	if hit.surface == TrackMap.ROAD:
		hit.surface = TrackMap.DIRT if str(settings.value("surface")) == "Dirt" else TrackMap.ICE

func _forgiving(found: Dictionary, _tile: Dictionary) -> void:
	if int(found["counter"]) > 3:
		found["counter"] = 0
```

## Pieces in the editor

The editor shows the running plugins' pieces on plugin pages after the ten categories, grouped by
category.

## Races on a track with plugin pieces

A race on a track with plugin pieces saves its time in the `.HIX`, never the `.HIG`. Its replay's
`.RPX` records the pieces' plugins and their race options.

### Race options

A plugin with pieces has race options by default: every option, unless the option has
`"race": false` ([options.md](options.md)). Such a plugin switches on or off only outside a race.

The race reads the race options of the pieces' plugins from the `.TRX`, not from the settings. A
replay's own values come first. The editor stores the settings' values in the track when it saves
the track (in the `.TRX`) and when it leaves (for the race that follows).

### Refused tracks

The game refuses a track in these cases, and a dialog shows the reasons. `TrackRegistry.problem`
holds the checks.

| Case | Reason |
|---|---|
| The `.TRX` cannot be read | It cannot be loaded, has an unknown format, or holds malformed values |
| A plugin is missing | The `.TRX` names a plugin that is not running at that version |
| A piece is missing | The `.TRX` names a piece that the plugin does not have |
| An option value is refused | A race option value cannot be applied |

### When a plugin fails or switches off

A failed plugin's pieces leave the editor, and the game refuses its tracks. A plugin that is
switched off loses its pieces in the same way. A race under way keeps the pieces until it ends.
