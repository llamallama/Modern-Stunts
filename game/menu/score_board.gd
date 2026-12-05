class_name ScoreBoard
extends RefCounted
## Not in the original: a track's .HIG and .HIX merged into one table, the
## COUNT fastest rows; with no .HIX times it is the .HIG's table.

## A plugin race's row, in the grass's dark green; a design choice.
const PLUGIN_COLOUR: int = MaterialColors.PALETTE_INDEX[MaterialColors.GROUND]
const LEGEND := "Green: raced with plugins"

var plain := HighScores.new()
var plugin := HighScores.new()


## Both files read; a missing or short one is empty. With `create_plain`
## such a .HIG is written empty (highscore_write_a(1)); false if that fails.
func load(data_dir: String, track_dir: String, track: String, create_plain := false) -> bool:
	var hix := HighScores.file_for(data_dir, track_dir, track, HighScores.PLUGIN)
	if not plugin.load(hix):
		plugin.clear(hix)
	var hig := HighScores.file_for(data_dir, track_dir, track)
	if plain.load(hig):
		return true
	if create_plain:
		return plain.write_empty(hig)
	plain.clear(hig)
	return true


## The rows shown, fastest first, as [table, row]. A .HIX row goes before the
## first .HIG row with a longer time, so a tie shows the .HIG's first.
func rows() -> Array:
	var shown := []
	var next := 0
	for row in HighScores.COUNT:
		while next < HighScores.COUNT and plugin.row_time(next) < plain.row_time(row):
			shown.append([plugin, next])
			next += 1
		shown.append([plain, row])
	return shown.slice(0, HighScores.COUNT)


## Whether a .HIX row is among those shown.
func shows_plugin_rows() -> bool:
	return rows().any(func(shown: Array) -> bool: return shown[0] == plugin)


## LEGEND centred at `y`, in PLUGIN_COLOUR.
func draw_legend(b: Bitmap8, fontn: GameFont, y: int) -> void:
	b.text(fontn, LEGEND, Dialog.centre_x(fontn, LEGEND), y, PLUGIN_COLOUR)


## The time a new entry must beat: the last row's.
func last_time() -> int:
	var last: Array = rows()[HighScores.COUNT - 1]
	return (last[0] as HighScores).row_time(last[1])


## A row's colour: the new entry's (dialogarg2), a plugin race's, or black.
func colour(table: HighScores, row: int) -> int:
	if row == table.highlight:
		return Dialog.BORDER_COLOUR
	return PLUGIN_COLOUR if table == plugin else 0


## highscore_text_unk into `b`: title at row 5, headers at 15 (outlined), the
## rows in FONTN from 0x19, 10 apart.
func draw(b: Bitmap8, font: GameFont, fontn: GameFont, main_res: ResFile, track: String) -> void:
	var title := Menus.text(main_res, "hs1") + " '" + track + "'"
	Menus.draw_outlined(b, font, title, Dialog.centre_x(font, title), 5, Dialog.DIALOG_FNT_COLOUR, 0)
	var heads := ["hs2", "hs3", "hs5", "hs4"]
	for i in 4:
		Menus.draw_outlined(b, font, Menus.text(main_res, heads[i]), HighScores.COLUMNS[i], 0x0F, Dialog.DIALOG_FNT_COLOUR, 0)
	var shown := rows()
	for i in shown.size():
		var table: HighScores = shown[i][0]
		var row: int = shown[i][1]
		var cols := table.columns(row)
		for c in 4:
			b.text(fontn, cols[c], HighScores.COLUMNS[c], i * 10 + 0x19, colour(table, row))
