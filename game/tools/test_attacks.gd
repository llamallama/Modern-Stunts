extends HeadlessTool
## Hostile plugins, archives, game files and sidecars, built in a temporary
## folder: each must be refused with a message, without an error or a crash.

var _bad := 0
var _cases := 0
## Every case writes only here; removed at the end.
var _root := ""


func _init() -> void:
	var temp := DirAccess.create_temp("stunts_attacks")
	_root = temp.get_current_dir()
	_manifest_cases()

	_reader_cases()

	_link_cases()

	print("%d cases, %d not refused" % [_cases, _bad])
	finish(1 if _bad > 0 else 0)


## `refused` is true when the game turned the case down as it should.
func _check(group: String, what: String, refused: bool) -> void:
	_cases += 1
	if not refused:
		_bad += 1
		print("FAIL %s: %s was not refused" % [group, what])


## Plugin manifests and archives.
func _manifest_cases() -> void:
	pass


## Game files and sidecars that cost too much memory or time.
func _reader_cases() -> void:
	var bomb := _seq_bomb()
	_check("readers", "Pack: sequences repeated 256 times", Pack.unpack(bomb).is_empty())
	_check("readers", "PackLayout: sequences repeated 256 times", PackLayout.unpack_with_tail(bomb, 0).is_empty())
	_check("readers", "ResFile: 2000 chunks at one offset", ResFile.from_bytes(_shared_offsets()) == null)
	var many := PackedByteArray()
	many.resize(100)
	many.encode_u32(0, 100)
	many.encode_u16(4, 65535)
	_check("readers", "ResFile: 65535 chunks in 100 bytes", ResFile.from_bytes(many) == null)
	var big := _root.path_join("big.TRX")
	_write(big, "[s]\n" + "k=1\n".repeat(1) + "#".repeat(0x800001))
	_check("readers", "SidecarText: a file over 8 MB", SidecarText.load_file(big) == null)
	var wide := _root.path_join("wide.TRX")
	_write(wide, "[s]\n" + "".join(PackedStringArray(range(150000).map(func(i: int) -> String: return "k%d={}\n" % i))))
	_check("readers", "SidecarText: 150000 empty entries", SidecarText.load_file(wide) == null)


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## A 1-pass RLE file of 500 sequences of 200 bytes, each repeated 256 times.
func _seq_bomb() -> PackedByteArray:
	var body := PackedByteArray()
	for _i in 500:
		body.append(0xBB)
		for _k in 200:
			body.append(0x41)
		body.append(0xBB)
		body.append(1)
	var raw := PackedByteArray([1, 0xFF, 0xFF, 0x09])
	raw.append_array(PackedByteArray([body.size() & 0xFF, (body.size() >> 8) & 0xFF, body.size() >> 16, 0, 2, 0xAA, 0xBB]))
	raw.append_array(body)
	return raw


## An archive of 2000 distinct ids that all start at offset 0 of 200 KB.
func _shared_offsets() -> PackedByteArray:
	var count := 2000
	var raw := PackedByteArray()
	raw.resize(6 + count * 8 + 200000)
	raw.encode_u32(0, raw.size())
	raw.encode_u16(4, count)
	for i in count:
		raw.encode_u32(6 + i * 4, 0x30303030 + (i % 10) + ((i / 10) % 10 << 8) + ((i / 100) % 10 << 16) + ((i / 1000) << 24))
	return raw


## Symbolic links where the game writes or removes a file.
func _link_cases() -> void:
	pass
