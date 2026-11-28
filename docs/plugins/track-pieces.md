Covers: game/modding/api/race_api.gd (add_piece), game/modding/track_registry.gd, game/sim/piece_map.gd, docs/formats.md (.TRX)

# Track pieces

A plugin can add track pieces to the editor with `race.add_piece` (feature `track_pieces`). A plugin that
adds one is a track plugin. The original's track file has
no room for new element ids. So each plugin piece stands on an original piece with the same
footprint, its stand-in:

- The `.TRK` holds the stand-in. DOS Stunts opens the track with the stand-in roads.
- A `.TRX` file beside the `.TRK` names the plugin, its version, the piece and its anchor tile. It
  also holds the values of the plugin's race options ([formats.md](../formats.md)).
- A `.TRK` without a `.TRX` is exactly the original's.

The stand-in sets everything the race's logic reads from the track:

- The footprint, 1x1 or 2x2.
- The editor's terrain rules.
- The path: the track check, the penalty pieces and the start. The road's exits are the stand-in's.
- The computer opponent's route.

The race's asm always runs on the stand-in. A piece changes the results through callables. Pick a
stand-in whose exits match the piece's road.

## Add a piece

Call `race.add_piece` in `_plugin_loaded`, outside a race:

```gdscript
var icon := files.load_sprite("ice_road.png")
race.add_piece("ice_road", {"stand_in": 0x04, "label": "Ice Road", "icon": icon, "model": _model, "point": _icy})
race.add_piece("icy_turn", {"stand_in": 0x0A, "label": "Icy Large Turn", "point": _icy, "path": _forgiving})
```

`race.add_piece(piece_id, spec)` returns false, with a warning, for an empty id, an id that the
plugin used already, a stand-in that the original's editor does not place, or a call during a race.
The id is the plugin's own, so two plugins can use the same one. The spec has these keys:

| Key | Meaning |
|---|---|
| `stand_in` | Required. The original element that the `.TRK` holds. It must be one of the pieces the original's editor offers (TEDIT.PRE's `pbox`). |
| `label` | The editor's name for the piece. Default: the id. |
| `category` | 1 to 10: the editor category whose plugin page lists the piece. Default: the stand-in's category. |
| `icon` | A `StuntsSprite` (from `files.load_sprite`) or an `Image`: the editor's picture, drawn over the tile's terrain. It has 16 pixels a tile and is transparent where the terrain shows. Default: the stand-in's icon. |
| `model` | `Callable(info) -> Node3D`: the race's drawing in place of the stand-in's ([views.md](views.md)). |
| `point` | `Callable(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i, tile: Dictionary)`: changes in place each probe result on the piece's tiles. A probe result has the surface, plane, terrain height and walls. |
| `path` | `Callable(found: Dictionary, tile: Dictionary)`: changes in place detect_penalty's result on the piece's tiles, for the player's car or a second player's. `found` has `found`, `piece` and `counter`. A counter above 3 is a penalty of counter * 3 seconds. |
| `solids` | `Callable(objects: Array[Vector3i], at: Vector2i, tile: Dictionary)`: changes in place the solid objects near the car on tile `at`, one of the piece's tiles. It can add, move or take out objects. |

`tile` is read-only and has these keys: `plugin`, `piece`, `stand_in`, `col`, `row`, `span` and
`center`. `col` and `row` are the anchor tile, with row 0 the southmost. `point`, `path` and
`solids` run in the race's fixed tick and follow the simulation's rules
([simulation.md](simulation.md#the-rules)): integers only, and no clock. They are not race code: each
is a function of its own arguments and gets no `sim`.

```gdscript
func _icy(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i, _tile: Dictionary) -> void:
	if hit.surface == TrackMap.ROAD:
		hit.surface = TrackMap.DIRT if str(settings.value("surface")) == "Dirt" else TrackMap.ICE

func _forgiving(found: Dictionary, _tile: Dictionary) -> void:
	if int(found["counter"]) > 3:
		found["counter"] = 0
```

The editor shows the running plugins' pieces on plugin pages after the ten categories, grouped by
category.

## Races on a track with plugin pieces

A race on a track with plugin pieces works as follows:

- It never enters a high score table.
- Its replay's `.RPX` records the pieces' plugins and their race options.
- It reads the plugins' race options from the `.TRX`, not from the settings. A replay's own values
  come first. The editor writes the settings' values to the `.TRX` when it saves the track or
  leaves it.

A plugin with pieces has race options by default: every option, unless the option is marked
`"race": false` ([options.md](options.md)). Such a plugin switches on or off only outside a race.

The game refuses a track, and shows the reasons in a dialog, in these cases:

- The `.TRX` names a plugin that is not running at that version.
- The `.TRX` names a piece that the plugin does not have.
- A race option value cannot be applied.

A failed plugin's pieces leave the editor, and the game refuses its tracks. A race under way keeps
the pieces until it ends.
