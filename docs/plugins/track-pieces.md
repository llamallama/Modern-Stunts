Covers: game/modding/track_registry.gd, game/modding/stunts_plugin.gd (add_piece), docs/formats.md (.TRX)

# Track pieces

A plugin can add track pieces to the editor (feature `track_pieces`). The original's track file has
no room for new element ids, so each plugin piece stands on an original piece of the same footprint,
its stand-in:

- The `.TRK` holds the stand-in, so DOS Stunts opens the track with the stand-in roads.
- A `.TRX` sidecar beside it names the plugin, its version, the piece and its anchor tile, and the
  values of the plugin's race options ([docs/formats.md](../formats.md)).
- A `.TRK` without a `.TRX` is exactly the original's.

The stand-in decides everything the race's logic reads from the track: the footprint (1x1 or 2x2),
the editor's terrain rules, the path (the track check, the penalty pieces, the start; the road's exits
are the stand-in's) and the computer opponent's route. The race's asm always runs on the stand-in; a
piece changes the result through callables. Pick the stand-in whose exits the piece's road has.

## Adding a piece

In `_plugin_loaded`:

```gdscript
# docs/plugin_examples/track_pieces/main.gd
var icon := _icon()
add_piece("ice_road", {"stand_in": 0x04, "label": "Ice Road", "icon": icon, "model": _model, "point": _icy})
add_piece("ice_road_ew", {"stand_in": 0x05, "label": "Ice Road", "icon": _turned(icon), "model": _model, "point": _icy})
add_piece("icy_turn", {"stand_in": 0x0A, "label": "Icy Large Turn", "point": _icy, "path": _forgiving})
```

`add_piece(name, spec)` returns false, with a warning, for a name the plugin used already or a stand-in
the original's editor does not offer. The spec:

| Key | Meaning |
|---|---|
| `stand_in` | Required. The original element the `.TRK` holds: one of the pieces the original's editor offers (TEDIT.PRE's `pbox`) |
| `label` | The editor's name for it (default the name) |
| `category` | 1-10: the editor category whose plugin page lists it (default the stand-in's) |
| `icon` | A `StuntsSprite` (`load_sprite`) or an `Image`: the editor's picture over the tile's terrain, 16 pixels a tile, transparent where the terrain shows (default the stand-in's) |
| `model` | `Callable(info) -> Node3D`: the race's drawing in place of the stand-in's ([views.md](views.md#models-per-track-element-or-terrain)) |
| `point` | `Callable(hit: TrackMap.Hit, pos: Vector3i, prev: Vector3i, tile: Dictionary)`: each probe result on its tiles, changed in place (surface, plane, terrain height, walls) |
| `path` | `Callable(found: Dictionary, tile: Dictionary)`: detect_penalty's result for the player on its tiles (`found`, `piece`, `counter`: counter above 3 is a penalty of counter * 3 seconds), changed in place |
| `solids` | `Callable(objects: Array[Vector3i], at: Vector2i, tile: Dictionary)`: the solid objects near the car on tile `at` of the piece, changed in place (added, moved, taken out) |

`tile` is read-only: `plugin`, `piece`, `stand_in`, `col`, `row` (the anchor, row 0 the southmost),
`span` and `center`. `point`, `path` and `solids` run in the race's fixed tick and follow the
simulation's rules ([simulation.md](simulation.md#the-rules)): integers, no clock.

```gdscript
func _icy(hit: TrackMap.Hit, _pos: Vector3i, _prev: Vector3i, _tile: Dictionary) -> void:
	if hit.surface == TrackMap.ROAD:
		hit.surface = TrackMap.DIRT if str(get_option("surface")) == "Dirt" else TrackMap.ICE

func _forgiving(found: Dictionary, _tile: Dictionary) -> void:
	if int(found["counter"]) > 3:
		found["counter"] = 0
```

The editor shows a plugin's pieces on plugin pages after the ten categories, grouped by category.

## Races on such a track

A race on a track with plugin pieces:

- never enters a high score table;
- records the pieces' plugins and their race options in its replay's `.RPX`;
- reads the plugins' race options from the `.TRX` (a replay's own values first), not from the
  settings. The `.TRX` takes the settings' values when the editor saves the track or leaves it.

A plugin with pieces has race options by default: every option, unless marked `"race": false`
([options.md](options.md#race-options)). It switches on or off only outside a race.

A track is refused, with the reasons in a dialog, when its sidecar names a plugin that is not running
at that version, a piece the plugin does not have, or a race option value that cannot be applied. A
failed plugin's pieces stay registered, but its tracks are refused and its pieces leave the editor.
