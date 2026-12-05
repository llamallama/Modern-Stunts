class_name HighScores
extends RefCounted
## td11_highscores, a track's .HIG (docs/formats.md): highscore_write_a/b,
## print_highscore_entry, enter_hiscore (seg000.asm). A .HIX (plugin races)
## has the same format.

const COUNT := 7
const ENTRY_SIZE := 0x34
## A .HIG's size; a longer file is read to this length.
const FILE_SIZE := COUNT * ENTRY_SIZE
const TIME := 0x32
## print_highscore_entry sets framespersec to 20 for the time.
const FPS := 20
## The columns of the table and of the track menu's best entry.
const COLUMNS := [0x10, 0x78, 0xE0, 0x110]
const PLAIN := ".HIG"
## Not in the original: the times of races with plugins on.
const PLUGIN := ".HIX"

var entries: Array[PackedByteArray] = []
## word_46170: the entries in the order shown.
var order: Array[int] = [0, 1, 2, 3, 4, 5, 6]
## byte_449CE: the row drawn in dialogarg2 (the new entry), 0xFF none.
var highlight := 0xFF
var path := ""


## The `ext` file beside the track (any case), else a new one named after it.
static func file_for(data_dir: String, track_dir: String, track: String, ext := PLAIN) -> String:
	var found := existing_file(data_dir, track_dir, track, ext)
	if found != "":
		return found
	return FileSelect.folder(data_dir, track_dir).path_join(track + ext)


## The `ext` file beside the track (any case), else "".
static func existing_file(data_dir: String, track_dir: String, track: String, ext := PLAIN) -> String:
	return FileSelect.file_path(data_dir, track_dir, track, ext.to_lower())


## The first FILE_SIZE bytes, as the original reads a longer file; empty when
## the file is shorter, missing or unreadable.
static func read_file(file: String) -> PackedByteArray:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or f.get_length() < FILE_SIZE:
		return PackedByteArray()
	return f.get_buffer(FILE_SIZE)


## highscore_write_a(0): the file read; false when it cannot be.
func load(file: String) -> bool:
	highlight = 0xFF
	order = [0, 1, 2, 3, 4, 5, 6]
	path = file
	var bytes := read_file(file)
	if bytes.size() < COUNT * ENTRY_SIZE:
		return false
	entries.clear()
	for i in COUNT:
		entries.append(bytes.slice(i * ENTRY_SIZE, (i + 1) * ENTRY_SIZE))
	return true


## highscore_write_a(1): every entry emptied (dots, "../....", no time) and
## written; false when it cannot be.
func write_empty(file: String) -> bool:
	clear(file)
	return _write(entries)


## Every entry emptied in memory; nothing written.
func clear(file: String) -> void:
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


func time_of(slot: int) -> int:
	return entries[slot].decode_u16(TIME)


## The time of the entry shown in `row`.
func row_time(row: int) -> int:
	return entries[order[row]].decode_u16(TIME)


## print_highscore_entry(row): name, car, opponent ("(..)" if it won), time.
func columns(row: int) -> PackedStringArray:
	var e := entries[order[row]]
	var opponent := _cstr(e, 0x2A)
	if e[0x29] == 1:
		opponent = "(" + opponent + ")"
	var time := e.decode_u16(TIME)
	return PackedStringArray([_cstr(e, 0), _cstr(e, 0x11), opponent, GameFont.format_time(0 if time == 0xFFFF else time, FPS, true)])


## enter_hiscore's first half: the new entry (0x34 bytes) into slot 6, shown
## before the first entry with a longer time.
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
	if SafeWrite.is_link(path):
		return false
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	for e in list:
		f.store_buffer(e)
	f.close()
	return true


## A C string from `offset`: up to the first 0, running into later fields.
static func _cstr(b: PackedByteArray, offset: int) -> String:
	var end := offset
	while end < b.size() and b[end] != 0:
		end += 1
	return b.slice(offset, end).get_string_from_ascii()
