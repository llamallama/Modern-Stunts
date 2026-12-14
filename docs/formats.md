# File formats

This page lists the byte layout of each file the game reads. The original's layouts are checked against its code. Offsets are in bytes from the start of the file or record. Numbers are little-endian. A `u16` is an unsigned 16-bit number, and an `s16` is a signed one.

This page does not list the limits that make the game refuse a file. Each parser keeps them as named constants, and the section for each format names its parser.

## Coordinates

The simulation uses the original's left-handed world. +X is east, +Y is up, and +Z is north. One tile is 1024 units. The simulation's `position.z` is Z minus 30720.

Godot is right-handed, so the game converts everything it draws:

| Value | Conversion |
| --- | --- |
| Position and shape vertices | (x, y, -z) |
| Element rotation | `-TAU * rot / 1024` about Y |
| Car | `Y(-heading) X(pitch) Z(-roll)` |
| Tile (col, row) | Godot z = -(row + 0.5) * tile |

Without this conversion, the whole game is drawn mirrored.

## Original files

### Packed files

The `.P3S`, `.PVS`, `.PES`, and `.PRE` files are packed. `Pack.unpack` in `game/sim/pack.gd` reads them.

When bit 7 of byte 0 is set, the file has several passes. The low bits of byte 0 give the pass count. A 4-byte header comes first, then the passes. When bit 7 is clear, the file is one pass.

Each pass starts with this header:

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 1 | Type: 1 is RLE, 2 is variable-length codes |
| 1 | 3 | Unpacked size |

The `.RES` files are not packed. `ResFile` reads a file as it is when its first four bytes give its own size.

### Resource archive

`ResFile` reads it.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | Size of the whole archive |
| 4 | 2 | Resource count |
| 6 | 4 per resource | Ids, four characters each |
| 6 + count * 4 | 4 per resource | Offsets, u32 |
| 6 + count * 8 | | Resource data |

Each offset counts from the start of the resource data. A resource ends where the next higher offset starts.

A text resource's id is `textresprefix`, which is 'e', followed by a three-letter id. For example, GAME.PRE holds `epre`, `ewww`, and `epen`, three texts that the race shows.

### Palette

The palette is the chunk `!pal` in `SDMAIN.PVS`. It has 16 header bytes, then 256 colors. Each color is three 6-bit values: red, green, and blue. The menus and the race both use this palette.

### Shape chunk

`StuntsShape.parse` reads one.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 1 | Vertex count |
| 1 | 1 | Primitive count |
| 2 | 1 | Paint count |
| 3 | 1 | Reserved |
| 4 | 6 per vertex | Vertices, three s16 each |
| next | 4 per primitive | First culling table |
| next | 4 per primitive | Second culling table |
| next | | Primitives |

Each primitive has a type byte and a flags byte. Then it has one material byte per paint, and then its vertex indices.

A material byte is not a palette index. It indexes `material_color_list`, a list of 129 words in `dseg.asm` that gives the palette index. `game/sim/material_colors.gd` holds the list, and `ShapeMesh.material_color` reads it. For example, the road's paints 19, 25, and 28 give palette entries 28, 200, and 112: gray asphalt, brown dirt, and pale ice. Material 16 is the ground color, palette 108. Material 17 is the sky color, palette 116.

`material_pattern_list` marks each dithered material with a 1. Its 4x4 pixel mask is in `material_pattern2_list`.

### 2D shape (SHAPE2D)

`StuntsSprite.parse` reads one.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 2 | Width |
| 2 | 2 | Height |
| 4 | 2 | Anchor x, s16 |
| 6 | 2 | Anchor y, s16 |
| 8 | 2 | Position x |
| 10 | 2 | Position y |
| 12 | 4 | Flags |
| 16 | | Pixels, one palette index each |

Palette index 0xFF is transparent. When the high nibble of byte 15 is 0, the high nibble of byte 14 gives the pixel order. The original's `file_unflip_shape2d` puts the pixels back in rows:

| Byte 14 high nibble | Pixel order |
| --- | --- |
| 1 | Column by column |
| 2 | Column by column, each column's even rows first and then its odd rows |
| 3 | Column by column twice: first the even rows of every column, then the odd rows of every column |

A shape shorter than its header states is padded with zero bytes. SDGAME2 holds `ex01` to `ex03`, the explosion, and `left` and `righ`, the turn arrows.

### EGA 2D shape (`.PES`)

`StuntsSprite.parse_ega` reads one. It has the SHAPE2D header, but the width is in bytes. Up to four bit planes of width times height bytes follow. Each byte holds eight pixels, the most significant bit first.

When the high nibble of byte 15 is clear, the planes whose bit is set in the high nibble of byte 14 are stored column by column.

Each pixel's value starts as the high nibble of byte 13. Bytes 12 to 15 belong to one plane each. The first of these bytes whose low nibble is 0 ends the list. When the pixel's bit in a plane is set, its value is ORed with the low nibble of that plane's byte. The screen's palette map then turns the value into a color.

### Font (`.FNT`)

FONTDEF, FONTN, and FONTLED are fonts. `GameFont` reads them as raw bytes. The original keeps the font's header in memory and uses some of its fields as working values while it draws.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 2 | Foreground color |
| 2 | 2 | Background color. The original's `sub_345BC` fills each clear bit with it. |
| 4 | 2 | x where a new line starts |
| 8 | 2 | x position. The drawing routines set it and move it along. |
| 0xA | 2 | y position. The drawing routines set it. |
| 0xC | 1 | Bytes per glyph row |
| 0xE | 2 | Glyph height |
| 0x10 | 2 | Character width |
| 0x12 | 2 | Line spacing, added to y at a new line |
| 0x14 | 1 | Not zero for a proportional font |
| 0x16 | 2 per glyph | 256 glyph offsets, 0 for no glyph |

The original's `font_set_unk` writes both colors in memory. A carriage return or a line feed starts a new line.

A glyph row holds one bit per pixel, the most significant bit first. In a fixed-width font, the byte at 0xC gives each row's length in bytes. In a proportional font, each glyph starts with a byte that holds its width in pixels. Each of its rows is that width divided by 8, rounded up, in bytes.

### Windscreen cracks

GAME.PRE holds the cracks that `WindscreenCrack` draws.

| Resource | Contents |
| --- | --- |
| `crak` | 8-byte records. Each record is four s16 values, x1, y1, x2, and y2, in the 320x200 picture. |
| `cinf` | An s16 stage count. Then one s16 per stage: the stage shows that many records from the start of `crak`. |

### Track (`.TRK`)

A track is 1802 bytes. `Track` reads it.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 900 | Items, 30 rows of 30 |
| 900 | 1 | Skybox |
| 901 | 900 | Terrain, 30 rows of 30 |
| 1801 | 1 | Last byte, kept as it is |

The two grids run in opposite directions. Item row i is at Z = i * 1024 + 512. Terrain row j is at Z = (29 - j) * 1024 + 512, because the original's `tile_south` counts from the north. In the view code, a tile's row is Z >> 10, which is the item row.

#### Items

An item byte indexes `TrackObjects.TABLE`. Each entry holds the shape name, the rotation, the overlay element, the paint job, the tile span, and the physical model. A rotation of 1024 is a full turn. An overlay index of 215 or more addresses `TrackObjects.TERRAIN[index - 215]`. For example, some `elsp` elements carry a `goup` slope overlay.

The tile span says whether an item also covers the tile to the east, the tile to the south, or both. The item is centered on the corner its tiles share. The other tiles hold filler bytes that point back to the anchor tile:

| Filler byte | Anchor tile |
| --- | --- |
| 0xFD | West and north |
| 0xFE | North |
| 0xFF | West |

#### Terrain

A terrain byte indexes `TrackObjects.TERRAIN`:

| Value | Terrain |
| --- | --- |
| 0 | Flat |
| 1 | Lake |
| 2 to 5 | Coast |
| 6 | Plateau |
| 7 to 10 | Slopes |
| 11 to 14 | Outer corners |
| 15 to 18 | Inner corners |

The plateau is 450 units high. Each element on terrain 6 sits on a `high` block, one per tile.

On slope terrain 7 to 10, each element is drawn as the original's `subst_hillroad_track` changes it. A road becomes its hill road, `rdup`. A ramp, a bridge, or a solid ramp becomes `elsp`, the slope's version. Any other element becomes element 0. The game draws no terrain under an element on a slope. `BtoVm` runs `subst_hillroad_track`, and `TrackScenery._build_items` draws the result.

### High scores (`.HIG`)

The high score file is beside the track. It holds 7 entries of 0x34 bytes, in the order the game shows them. `HighScores` reads and writes it, as the original's `highscore_write_a` and `highscore_write_b` do.

| Offset | Field |
| --- | --- |
| 0 | Name |
| 0x11 | Car |
| 0x29 | 1 when the opponent won, which the list shows in brackets |
| 0x2A | Opponent |
| 0x32 | Time in 20ths of a second, u16. 0xFFFF is no time. |

### Plugin race times (`.HIX`)

A `.HIX` beside the track holds the times of races run with sim plugins or plugin pieces, in the `.HIG`'s format. The original never reads it. `ScoreBoard` shows the 7 fastest entries from both files. In a tie, the `.HIG` entry comes first. A race enters only when it beats the last time that `ScoreBoard` shows. A plain race's entry goes in the `.HIG`, and a plugin race's entry goes in the `.HIX`. The track editor empties an existing `.HIX` when it saves the track, as it does the `.HIG`.

### Replay (`.RPL`)

`ReplayFile` reads it.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | Car id |
| 4 | 1 | Paint |
| 5 | 1 | Gearbox |
| 6 | 1 | Opponent |
| 7 | 4 | Opponent's car id |
| 11 | 1 | Opponent's paint |
| 12 | 1 | Opponent's gearbox |
| 13 | 9 | Track name |
| 0x16 | 2 | `framespersec` |
| 0x18 | 2 | `game_recordedframes`, the tick count |
| 0x1A | 1802 | The track, as in a `.TRK` |
| 0x724 | 1 per tick | Input |

These first 26 bytes are the original's GAMEINFO. The game reads `framespersec` as the original does. It takes the low byte and sign-extends it.

### Car mesh (`.H3D`)

Chocolate Stunts' high-resolution car shapes are in an `.H3D` file beside `ST<id>.P3S`. `StuntsData.load_h3d_shape` reads it.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | "H3D" and a zero byte |
| 4 | 2 | Version, 2 or 3 |
| 6 | 2 | Entry count |
| 8 | 4 | Version 3 only: scale numerator and denominator, u16 each |
| 8 or 12 | 12 per entry | Entries |

Each entry has a four-character name, `car0` to `car2`, then a u32 offset and a u32 length.

`StuntsShape.parse_h3d` reads one entry:

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 2 | Vertex count |
| 2 | 2 | Primitive count |
| 4 | 2 | Paint count |
| 6 | 2 | Fraction bits |
| 8 | 6 per vertex | Vertices, three s16 each |
| next | | Two culling tables and primitives, as in a shape chunk |

The first 32 vertices are whole numbers. The wheels of the classic shape in `ST<id>.P3S` replace vertices 8 to 31. The other vertices are divided by 2 to the power of the fraction bits. A primitive's vertex indices are u16 when there are more than 255 vertices.

In version 3, every vertex is scaled by the numerator over the denominator. X and z are scaled about 0. Y is scaled about -6 for the racing shapes and about 0 for `car0`.

## Files the game adds

### Shared sidecar rules

The `.TRX` and `.RPX` sidecars are text in the format that Godot's `ConfigFile.save` writes. `SidecarText` reads them without `ConfigFile`, so it reads only the values the game writes:

- null, bools, numbers, and strings
- a PackedStringArray of strings
- arrays and string-keyed dictionaries of these, at most two levels deep

A comma before a closing `]`, `}`, or the `)` of a PackedStringArray is read, as `ConfigFile` reads it. A comment or any other constructor makes the file unreadable.

Each sidecar has the name of its track or replay. Its extension is upper case when the original file's extension is upper case, and lower case otherwise.

### Track sidecar (`.TRX`)

A track with plugin pieces has a `.TRX`. A vanilla track has none, and the game reads a `.TRK` without one exactly as the original does.

The `.TRK` holds each piece's original stand-in. `Track` reads the sidecar. `PieceMap` leaves out a piece whose anchor tile no longer holds its stand-in. `TrackRegistry.problem` says when a track is refused.

| Section | Key | Value |
| --- | --- | --- |
| `[trx]` | format | 2 with option sections, else 1. The game reads both. |
| `[plugins]` | versions | A Dictionary of plugin id to version |
| `[pieces]` | tiles | An Array of {plugin, piece, col, row}. The tile is the piece's anchor. Rows are in file order, and row 0 is the southmost. |
| `[options.<id>]` | each option | The value of each option of that plugin that changes the race |

The option values are the settings when the editor saved the track. In a race on that track, they replace the player's settings for those plugins.

### Replay sidecar (`.RPX`)

A replay made with sim or track plugins on has an `.RPX` beside its `.RPL`. A vanilla replay has none. `ReplayFile.plugin_problem` says when a replay is refused.

| Section | Key | Value |
| --- | --- | --- |
| `[sidecar]` | format | 2 with option sections, else 1. The game reads both. |
| `[sidecar]` | frames | The tick count |
| `[plugins]` | plugin id | "version" for each sim or track plugin the race ran with. " failed" follows the version of a plugin that had failed. |
| `[actions]` | names | The recorded plugin actions, by bit. Cosmetic actions are left out. A tick value's bits are named `<name>#<bit>`, the low bit first. |
| `[ticks]` | count | The tick count |
| `[ticks]` | bits | One little-endian int64 per tick, compressed with zlib, then base64 |
| `[options.<id>]` | each option | The value of each option of that plugin that changes the race, the track's pieces included |
| `[track]` | versions, tiles | As in a `.TRX`, for a track with plugin pieces |
| `[race]` | human_opponent | true when the opponent menu's second player drove the opponent's car |

While the replay plays, its option values replace the player's settings. When `human_opponent` is true, the `.RPL` still names the stand-in driver.

### Settings (`user://settings.cfg`)

The original keeps no settings. `GameSettings` writes this file in Godot's `ConfigFile` format on every change. It reads the file at launch through `SettingsText`. A missing file gives the defaults.

| Section | Key | Value |
| --- | --- | --- |
| `[sound]` | music, effects | 1 on, the default, or 0 off. The original's flags are `audioflag2` and `audioflag6`. |
| `[sound]` | card | `ad`, `mt`, or a plugin's sound card id. With no card kept, the game uses `mt` when it finds the MT-32 ROMs, else `ad`. |
| `[window]` | mode | `maximized`, the default, `windowed`, or `fullscreen` |
| `[window]` | size | A Vector2i, for `windowed` |
| `[stunts]` | folder | The Stunts 1.1 folder the player picked |
| `[graphics]` | fps_counter | 1 on, or 0 off, the default |
| `[input]` | each action | The keys bound to it. An action not listed has its defaults. |
| `[controllers]` | bindings | A Dictionary of action to its controller inputs |
| `[controllers]` | rumble | true, the default, or false |
| `[controllers]` | rumble_off | The rumble kinds switched off |
| `[controllers]` | lights | true, the default, or false. When true, a controller's light shows the car's color in a race and on the car menu. |
| `[plugins]` | plugin id | true or false |
| `[warnings]` | outside_plugins | true once the player accepted the warning about plugins from outside the game |
| `[plugin.<id>]` | each option | That plugin's own options |

A plugin missing from `[plugins]` is off. The exceptions are the game's own plugins and those in the `--plugins-dir` folder, which take their `default_on`.

A plugin option may hold any built-in type, with Arrays and Dictionaries of them nested up to 64 levels. The game keeps each value's type.

`SettingsText` drops a value that it cannot read, and keeps the rest of the file. `GameSettings` uses the default for a value of the wrong type or out of range. It renames an unreadable file to `settings.cfg.bad`, or to `settings.cfg.bad.1` and so on when that name is taken, so it never writes over an earlier one.
