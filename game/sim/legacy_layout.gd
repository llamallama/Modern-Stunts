class_name LegacyLayout
extends RefCounted
## detect_penalty reads td01_track_file_cpy[-1]: what lies at trakdata+0xFFFE,
## given the race's load order. Chocolate's setup_legacy_penalty_route_word.

const PARAGRAPH := PackLayout.PARAGRAPH
const TRAKDATA_PARAGRAPHS := 1728
const CVX_PARAGRAPHS := 1401
const ALIAS_OFFSET := 0xFFFE
const NO_PIECE := 0x7FFF


## `card`: audiodriverstring ("ad", "pc", "mt"); the oracle dumps used "pc".
## A word inside a car shape counts as no piece; `opponent_car` "" for none.
static func penalty_route_word(game_dir: String, player_car: String, opponent_car: String, card: String) -> int:
	var cursor := (TRAKDATA_PARAGRAPHS + CVX_PARAGRAPHS) * PARAGRAPH
	var player := _car_paragraphs(game_dir, player_car)
	cursor += player * PARAGRAPH
	if opponent_car != "":
		if opponent_car.to_upper() == player_car.to_upper():
			cursor += (player + 1) * PARAGRAPH
		else:
			cursor += _car_paragraphs(game_dir, opponent_car) * PARAGRAPH
	for file in ["%sENG1.VCE" % card.to_upper(), "GEENG.SFX", "FONTLED.FNT"]:
		var bytes := ResFile.read_capped(game_dir.path_join(file), Pack.MAX_SIZE)
		var length := PackLayout.paragraphs(bytes.size()) * PARAGRAPH
		if ALIAS_OFFSET >= cursor and ALIAS_OFFSET + 1 < cursor + length:
			var at := ALIAS_OFFSET - cursor
			return bytes.decode_u16(at) if at + 1 < bytes.size() else NO_PIECE
		cursor += length
	return NO_PIECE


## file_decomp_paras on ST<id>.P3S, else file_paras on .3SH; vanilla file first,
## so a plugin's new look for a car leaves the race as it is.
static func _car_paragraphs(game_dir: String, id: String) -> int:
	var dir := StuntsData.car_dir(game_dir, id)
	var stem := dir.path_join("ST%s" % id.to_upper())
	var packed := GameFiles.vanilla_has(stem + ".P3S")
	if not packed and not GameFiles.vanilla_has(stem + ".3SH"):
		packed = GameFiles.exists(stem + ".P3S")  # a car only a plugin has
	if packed:
		var head := GameFiles.read_vanilla_first(stem + ".P3S")
		if head.size() >= 6 and head.decode_u32(0) == head.size():
			return PackLayout.paragraphs(head.size())  # a plugin's, given unpacked by chunk
		if head.size() >= 4:
			return PackLayout.paragraphs(head.decode_u16(1) | (head[3] << 16))
	return PackLayout.paragraphs(GameFiles.read_vanilla_first(stem + ".3SH").size())
