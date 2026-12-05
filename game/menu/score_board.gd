class_name ScoreBoard
extends RefCounted
## Not in the original: a track's .HIG and .HIX merged into one table, the
## COUNT fastest rows; with no .HIX times it is the .HIG's table.

## A plugin race's row, in the menus' pink, and its name; a design choice.
const PLUGIN_COLOUR := Menus.FRAME_COLOUR_A
const PLUGIN_COLOUR_NAME := "Pink"
const LEGEND := PLUGIN_COLOUR_NAME + ": raced with plugins"

var plain := HighScores.new()
var plugin := HighScores.new()
## Whether load read the .HIG.
var _plain_found := false


## Both files read; a missing or short one is empty, and nothing is written.
func load(data_dir: String, track_dir: String, track: String) -> void:
	var hix := HighScores.file_for(data_dir, track_dir, track, HighScores.PLUGIN)
	if not plugin.load(hix):
		plugin.clear(hix)
	var hig := HighScores.file_for(data_dir, track_dir, track)
	_plain_found = plain.load(hig)
	if not _plain_found:
		plain.clear(hig)


## highscore_write_a(1) on a .HIG that load did not read; false if it fails.
func ensure_plain_file() -> bool:
	return _plain_found or plain.write_empty(plain.path)


## The rows shown as [table, row]: each .HIX row before the first .HIG row
## with a longer time. Both files are sorted, as write() stores them.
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
