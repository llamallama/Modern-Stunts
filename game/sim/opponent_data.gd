class_name OpponentData
extends RefCounted
## A computer driver from the game folder's OPP<n>.RES or OPP<n>.PRE (file_load_resfile tries .RES
## first), n = gameconfig.game_opponenttype. The race uses `nam` (the driver's initials, text
## resource "enam"), `sped` (16 speeds: [0] lowers the engine's pull in update_car_speed, the rest
## are the target speeds sub_18D60 picks per path piece) and the route load_opponent_data
## (BtoVm.load_opponent) works out from them. The rest of the file (`edes`, `ed*`/`ev*`
## texts, `winn`/`lose`) belongs to the menus and the evaluation screen.
##
## The opponent's car is not part of the file: the original's menu gives it the player's car with
## the other paint (game_playermaterial xor 1) unless another is picked.

var number := 0
var initials := ""
var sped := PackedByteArray()
var path := PackedByteArray()
var nam := PackedByteArray()
var res: ResFile


## The drivers in the game folder: OPP1, OPP2, ... up to the first number with no file.
static func numbers(dir: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n := 1
	while _file(dir, n) != "":
		out.append(n)
		n += 1
	return out


static func load_driver(dir: String, n: int) -> OpponentData:
	var file := _file(dir, n)
	if file == "":
		return null
	var r := ResFile.load_file(file)
	if r == null or not r.chunks.has("sped"):
		return null
	var o := OpponentData.new()
	o.number = n
	o.res = r
	o.sped = r.chunks["sped"]
	o.path = r.chunks.get("path", PackedByteArray())
	o.nam = r.chunks.get("enam", PackedByteArray([0]))
	o.initials = o.nam.get_string_from_ascii()
	return o


static func _file(dir: String, n: int) -> String:
	for ext in [".RES", ".PRE"]:
		var path := dir.path_join("OPP%d%s" % [n, ext])
		if FileAccess.file_exists(path):
			return path
	return ""
