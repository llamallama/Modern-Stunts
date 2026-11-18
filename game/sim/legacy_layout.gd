class_name LegacyLayout
extends RefCounted
## The word the original's detect_penalty reads at td01_track_file_cpy[-1]: the index -1 wraps its offset to
## 0xFFFE in the trakdata segment, so it reads whatever the memory manager put 65534 bytes after the trakdata
## block's start. The race loads, in order: trakdata (1728 paragraphs), the state copies (cvx, 1401), the
## player's car shapes (ST<id>.P3S unpacked, or .3SH), the opponent's (a paragraph more when it is the same
## car), the engine voice (<card>ENG1.VCE), the engine effects (GEENG.SFX) and the LED font (FONTLED.FNT).
## A word inside one of the last three is read from its file; inside a car shape it is treated as no valid
## piece (0x7FFF). Chocolate Stunts' setup_legacy_penalty_route_word (car/carsetup.c), checked against
## the original's own state dumps. A car's shape file is the one the game folder or cars/ has, a plugin's
## only for a car that only a plugin has (GameFiles.read_vanilla_first): a plugin's new look for a car
## leaves the race as it is.

const PARAGRAPH := PackLayout.PARAGRAPH
const TRAKDATA_PARAGRAPHS := 1728
const CVX_PARAGRAPHS := 1401
const ALIAS_OFFSET := 0xFFFE
const NO_PIECE := 0x7FFF


## `card` is the sound driver's two letters (audiodriverstring): "ad" AdLib, "pc" the PC speaker (the
## original's default, which its replay dumps were made with), "mt" MT-32. `opponent_car` is "" without one.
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
		var bytes := FileAccess.get_file_as_bytes(game_dir.path_join(file))
		var length := PackLayout.paragraphs(bytes.size()) * PARAGRAPH
		if ALIAS_OFFSET >= cursor and ALIAS_OFFSET + 1 < cursor + length:
			var at := ALIAS_OFFSET - cursor
			return bytes.decode_u16(at) if at + 1 < bytes.size() else NO_PIECE
		cursor += length
	return NO_PIECE


## file_decomp_paras on ST<id>.P3S (its header's 24-bit unpacked size), else file_paras on ST<id>.3SH.
static func _car_paragraphs(game_dir: String, id: String) -> int:
	var dir := StuntsData.car_dir(game_dir, id)
	var stem := dir.path_join("ST%s" % id.to_upper())
	var packed := GameFiles.vanilla_has(stem + ".P3S")
	if not packed and not GameFiles.vanilla_has(stem + ".3SH"):
		packed = GameFiles.exists(stem + ".P3S")  # a car only a plugin has
	if packed:
		var head := GameFiles.read_vanilla_first(stem + ".P3S")
		if head.size() >= 6 and head.decode_u32(0) == head.size():
			return PackLayout.paragraphs(head.size())  # a plugin's, given chunk by chunk (GameFiles.bytes)
		if head.size() >= 4:
			return PackLayout.paragraphs(head.decode_u16(1) | (head[3] << 16))
	return PackLayout.paragraphs(GameFiles.read_vanilla_first(stem + ".3SH").size())
