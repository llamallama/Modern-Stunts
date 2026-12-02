extends "api_group.gd"
## The entry object's `files`. It reads the plugin's folder and music/, and it
## reads and writes the plugin's data folder, which switch-off keeps.

## Where a call looks: the plugin's own folder, its data folder, or music/.
## Only has, list and load_sound take MUSIC; the other calls refuse it.
enum { OWN, DATA, MUSIC }

## Design choice: far above any song, so a huge file can't stall the game.
const MAX_SOUND_BYTES := 256 * 1024 * 1024


func _init(record: PluginRecord) -> void:
	super(record, "files")


## True when file `name` exists. False for a bad name, and when it does not
## exist (no warning).
func has(name: String, where := OWN) -> bool:
	if _off("has"):
		return false
	var file := _path("has", name, where, false, true)
	return file != "" and PluginHost.plugin_file_exists(file)


## The file names in `folder`, less bad names. Empty for a bad name, and when
## the folder does not exist (no warning).
func list(folder := "", where := OWN) -> PackedStringArray:
	var out := PackedStringArray()
	if _off("list"):
		return out
	var dir := _path("list", folder, where, true, true)
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return out
	for file in PluginHost.files_at(dir):
		if name_problem(file) == "":
			out.append(file)
	return out


## The file's bytes. Empty when it cannot be read.
func read_bytes(name: String, where := OWN) -> PackedByteArray:
	if _off("read_bytes"):
		return PackedByteArray()
	var bytes: Variant = _read("read_bytes", name, where)
	return bytes if bytes != null else PackedByteArray()


## The file as UTF-8 text. "" when it cannot be read.
func read_text(name: String, where := OWN) -> String:
	if _off("read_text"):
		return ""
	var bytes: Variant = _read("read_text", name, where)
	return (bytes as PackedByteArray).get_string_from_utf8() if bytes != null else ""


## An image (png, jpg, webp, bmp, tga, svg, ktx). Null when unreadable.
func load_image(name: String, where := OWN) -> Image:
	if _off("load_image"):
		return null
	return _image("load_image", name, where)


## The image in the game's palette as a sprite at (x, y). Null when unreadable.
func load_sprite(name: String, where := OWN, x := 0, y := 0) -> StuntsSprite:
	if _off("load_sprite"):
		return null
	var image := _image("load_sprite", name, where)
	if image == null:
		return null
	return StuntsSprite.from_image(image, _record.host.game.palette(), x, y)


## A sound (wav, ogg, mp3), looping when `loop`. Null when unreadable or
## over MAX_SOUND_BYTES.
func load_sound(name: String, where := OWN, loop := false) -> AudioStream:
	if _off("load_sound"):
		return null
	var bytes: Variant = _read("load_sound", name, where, MAX_SOUND_BYTES, true)
	if bytes == null:
		return null
	var stream := _decode_sound(bytes, name.get_extension(), loop)
	if stream == null:
		_refuse("load_sound", "%s is not a sound it can read" % name)
	return stream


## A glTF scene as a new node tree, for views.add_node. Null when unreadable.
func load_scene(name: String, where := OWN) -> Node:
	if _off("load_scene"):
		return null
	var file := _existing("load_scene", name, where)
	if file == "":
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(file, state)
	if err != OK:
		_refuse("load_scene", "cannot read the glTF scene %s (error %d)" % [name, err])
		return null
	return doc.generate_scene(state)


## One of the plugin's scripts, picked at run time. Null when it cannot load.
func load_script(name: String) -> GDScript:
	if _off("load_script"):
		return null
	if name.get_extension() != "gd":
		_refuse("load_script", "%s is not a .gd script" % name)
		return null
	var file := _existing("load_script", name, OWN)
	if file == "":
		return null
	var script := load(file) as GDScript
	if script == null or not script.can_instantiate():
		_refuse("load_script", "%s did not compile (see the error above)" % name)
		return null
	return script


## Makes `folder` in the data folder. True when it exists already. False for
## a bad name or a failure.
func make_folder(folder: String) -> bool:
	if _off("make_folder"):
		return false
	var dir := _data_path("make_folder", folder, true)
	if dir == "":
		return false
	var err := DirAccess.make_dir_recursive_absolute(dir)
	if err != OK:
		return _refuse("make_folder", "cannot make %s (error %d)" % [folder, err])
	return true


## Writes `bytes` to `name` in the data folder. False for a bad name or a
## failure.
func write_bytes(name: String, bytes: PackedByteArray) -> bool:
	if _off("write_bytes"):
		return false
	return _write("write_bytes", name, bytes)


## Writes `text` as UTF-8 to `name` in the data folder. False as write_bytes.
func write_text(name: String, text: String) -> bool:
	if _off("write_text"):
		return false
	return _write("write_text", name, text.to_utf8_buffer())


## Where `name` lies in `where`, MUSIC only when `takes_music`; "" for a bad
## name or place, with a warning.
func _path(call_name: String, name: String, where: int, folder := false, takes_music := false) -> String:
	var why := name_problem(name, folder)
	if why != "":
		_refuse(call_name, why)
		return ""
	match where:
		OWN:
			return _record.info.dir.path_join(name)
		DATA:
			var dir := _record.host.data_dir(_id(), false)
			return dir.path_join(name) if dir != "" else ""
		MUSIC:
			if not takes_music:
				_refuse(call_name, "MUSIC holds sounds for has, list and load_sound")
				return ""
			return LaunchFlags.content_dir("music").path_join(name)
	_refuse(call_name, "where is OWN, DATA or MUSIC, not %d" % where)
	return ""


## The data folder's `name`, the data folder made first.
func _data_path(call_name: String, name: String, folder := false) -> String:
	var why := name_problem(name, folder)
	if why != "":
		_refuse(call_name, why)
		return ""
	var dir := _record.host.data_dir(_id(), true)
	if dir == "":
		_refuse(call_name, "the data folder could not be made")
		return ""
	return dir.path_join(name)


## `name`'s place when it is a file that exists, else "" with a warning.
func _existing(call_name: String, name: String, where: int, takes_music := false) -> String:
	var file := _path(call_name, name, where, false, takes_music)
	if file == "":
		return ""
	if not PluginHost.plugin_file_exists(file):
		_refuse(call_name, "%s does not exist" % name)
		return ""
	return file


## The file's bytes, or null with a warning when it cannot be read.
func _read(call_name: String, name: String, where: int, limit := 0, takes_music := false) -> Variant:
	var file := _existing(call_name, name, where, takes_music)
	if file == "":
		return null
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		_refuse(call_name, "cannot read %s (error %d)" % [name, FileAccess.get_open_error()])
		return null
	# one open, read to its measured length, so a growing file stays capped
	var length := f.get_length()
	if limit > 0 and length > limit:
		_refuse(call_name, "%s is over %d MB" % [name, limit >> 20])
		return null
	return f.get_buffer(length)


func _image(call_name: String, name: String, where: int) -> Image:
	var bytes: Variant = _read(call_name, name, where)
	if bytes == null:
		return null
	var image := _decode_image(bytes, name.get_extension())
	if image == null:
		_refuse(call_name, "%s is not an image it can read" % name)
	return image


func _write(call_name: String, name: String, bytes: PackedByteArray) -> bool:
	var file := _data_path(call_name, name)
	if file == "":
		return false
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f == null:
		return _refuse(call_name, "cannot write %s (error %d)" % [name, FileAccess.get_open_error()])
	f.store_buffer(bytes)
	var err := f.get_error()
	f.close()
	if err != OK:
		return _refuse(call_name, "cannot write %s (error %d)" % [name, err])
	return true


static func _decode_image(bytes: PackedByteArray, extension: String) -> Image:
	var image := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match extension.to_lower():
		"png":
			err = image.load_png_from_buffer(bytes)
		"jpg", "jpeg":
			err = image.load_jpg_from_buffer(bytes)
		"webp":
			err = image.load_webp_from_buffer(bytes)
		"bmp":
			err = image.load_bmp_from_buffer(bytes)
		"tga":
			err = image.load_tga_from_buffer(bytes)
		"svg":
			err = image.load_svg_from_buffer(bytes)
		"ktx":
			err = image.load_ktx_from_buffer(bytes)
	return image if err == OK else null


static func _decode_sound(bytes: PackedByteArray, extension: String, loop: bool) -> AudioStream:
	match extension.to_lower():
		"wav":
			var wav := AudioStreamWAV.load_from_buffer(bytes)
			if wav != null and loop:
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
			return wav
		"ogg":
			var ogg := AudioStreamOggVorbis.load_from_buffer(bytes)
			if ogg != null:
				ogg.loop = loop
			return ogg
		"mp3":
			var mp3 := AudioStreamMP3.load_from_buffer(bytes)
			if mp3 != null:
				mp3.loop = loop
			return mp3
	return null
