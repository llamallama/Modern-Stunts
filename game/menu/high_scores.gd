class_name HighScores
extends RefCounted
## td11_highscores, a track's .HIG file: 7 entries of 0x34 bytes (name at 0, car at 0x11, a flag at
## 0x29 (1: the opponent won, its column in brackets), the opponent column at 0x2A, the time in
## 20ths of a second at 0x32, 0xFFFF for none), shown in the order of word_46170.
## highscore_write_a (read, or write the empty table), print_highscore_entry, highscore_text_unk
## (the table), enter_hiscore and highscore_write_b (asmorig/seg000.asm).

const COUNT := 7
const ENTRY_SIZE := 0x34
const TIME := 0x32
## print_highscore_entry sets framespersec to 20 for the time.
const FPS := 20
## The columns of the table and of the track menu's best entry.
const COLUMNS := [0x10, 0x78, 0xE0, 0x110]

var entries: Array[PackedByteArray] = []
## word_46170: the entries in the order shown.
var order: Array[int] = [0, 1, 2, 3, 4, 5, 6]
## byte_449CE: the row drawn in dialogarg2 (the new entry), 0xFF none.
var highlight := 0xFF
var path := ""


## The .HIG beside the track (any case); for a new file, the track's name with ".HIG".
static func file_for(data_dir: String, track_dir: String, track: String) -> String:
	var found := FileSelect.file_path(data_dir, track_dir, track, ".hig")
	if found != "":
		return found
	return FileSelect.folder(data_dir, track_dir).path_join(track + ".HIG")


## highscore_write_a(0): the file read; false when it cannot be.
func load(file: String) -> bool:
	highlight = 0xFF
	order = [0, 1, 2, 3, 4, 5, 6]
	path = file
	var bytes := FileAccess.get_file_as_bytes(file)
	if bytes.size() < COUNT * ENTRY_SIZE:
		return false
	entries.clear()
	for i in COUNT:
		entries.append(bytes.slice(i * ENTRY_SIZE, (i + 1) * ENTRY_SIZE))
	return true


## highscore_write_a(1): every entry emptied (dots, "../....", no time) and the file written; false
## when it cannot be.
func write_empty(file: String) -> bool:
	highlight = 0xFF
	order = [0, 1, 2, 3, 4, 5, 6]
	path = file
	entries.clear()
	for i in COUNT:
		var e := PackedByteArray()
		e.resize(ENTRY_SIZE)
		# the 20 dots of the name run into the car's 23, which end at 0x28
		for k in 0x28:
			e[k] = 0x2E
		e[0x28] = 0
		e[0x29] = 0
		var opp := "../....".to_ascii_buffer()
		for k in opp.size():
			e[0x2A + k] = opp[k]
		e[0x31] = 0
		e.encode_u16(TIME, 0xFFFF)
		entries.append(e)
	return _write(entries)


func time_of(slot: int) -> int:
	return entries[slot].decode_u16(TIME)


## print_highscore_entry(row): name, car, opponent (in brackets when it won) and time.
func columns(row: int) -> PackedStringArray:
	var e := entries[order[row]]
	var opponent := _cstr(e, 0x2A)
	if e[0x29] == 1:
		opponent = "(" + opponent + ")"
	var time := e.decode_u16(TIME)
	return PackedStringArray([_cstr(e, 0), _cstr(e, 0x11), opponent, GameFont.format_time(0 if time == 0xFFFF else time, FPS, true)])


## highscore_text_unk into `b`: "FASTEST TIMES for 'track'" centred at row 5, the headers NAME, CAR,
## OPP., TIME at row 15 (outlined), then the 7 rows in FONTN from row 0x19, 10 apart, the new one
## in dialogarg2.
func draw_table(b: Bitmap8, font: GameFont, fontn: GameFont, main_res: ResFile, track: String) -> void:
	var title := Menus.text(main_res, "hs1") + " '" + track + "'"
	Menus.draw_outlined(b, font, title, Dialog._trunc_half(320 - font.text_width(title)), 5, Dialog.DIALOG_FNT_COLOUR, 0)
	var heads := ["hs2", "hs3", "hs5", "hs4"]
	for i in 4:
		Menus.draw_outlined(b, font, Menus.text(main_res, heads[i]), COLUMNS[i], 0x0F, Dialog.DIALOG_FNT_COLOUR, 0)
	for row in COUNT:
		var colour := Dialog.BORDER_COLOUR if row == highlight else 0
		var cols := columns(row)
		for i in 4:
			b.text(fontn, cols[i], COLUMNS[i], row * 10 + 0x19, colour)


## enter_hiscore's first half: where `time` goes (before the first entry with a longer time), the
## new entry in slot 6 (the last one's), shown at that row. `entry` is its 0x34 bytes.
func insert(time: int, entry: PackedByteArray) -> void:
	var at := 0
	order = [0, 1, 2, 3, 4, 5, 6]
	while at < COUNT and time_of(at) <= time:
		order[at] = at
		at += 1
	highlight = at
	for i in range(at, 6):
		order[i + 1] = i
	order[at] = 6
	entries[6] = entry


## highscore_write_b: the entries written in the order shown.
func write() -> bool:
	var sorted: Array[PackedByteArray] = []
	for i in COUNT:
		sorted.append(entries[order[i]])
	return _write(sorted)


func _write(list: Array[PackedByteArray]) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	for e in list:
		f.store_buffer(e)
	f.close()
	return true


## A C string from `offset` (strcpy: up to the first 0, through the next fields if need be).
static func _cstr(b: PackedByteArray, offset: int) -> String:
	var end := offset
	while end < b.size() and b[end] != 0:
		end += 1
	return b.slice(offset, end).get_string_from_ascii()
