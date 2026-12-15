class_name StuntsFolder
extends RefCounted
## The folder of the original's files, which must be Broderbund Stunts 1.1;
## a player without one beside the game picks it in the system's folder picker,
## after a dialog drawn as the original's are (show_dialog, seg008.asm).

## SHA-256 of Broderbund Stunts 1.1's GAME.PRE. Every other release has a
## different GAME.PRE, so this hash identifies 1.1.
const GAME_PRE_SHA256 := "1607dd74537cb16f723b9e15b840f4f3d6b8dabe268e11030d0007652d350fb7"
## GAME.PRE's SHA-256 in the other releases, from the Stunts wiki's downloads.
const OTHER_VERSIONS := {
	"0f1a3a1034ae05c0e14ce53b9efcad02d49de163a54437d4f88afe067b963698": "Broderbund Stunts 1.0",
	"79814f1a0091b236553095e3e6d0262fbc55e03b321cb9858e7f3877dc05bed2": "Mindscape 4D Sports Driving 1.1 from December 1990",
	"f44f93a1770fae379459b5304bb4c1fafd5ec76d0ff99f39bb219f346707a387": "Mindscape 4D Sports Driving 1.1 from February 1991",
}
const WANTED := "Broderbund Stunts 1.1"
const UNKNOWN := "a version of Stunts other than 1.1"
const NEEDS := "Modern Stunts needs the files from Broderbund Stunts 1.1."
const MISSING := "Modern Stunts needs your own copy of Broderbund Stunts 1.1. Put its files in %s, or browse to where they are."
const WRONG := "%s holds %s. Replace it with Broderbund Stunts 1.1, or browse to where that is."

## The dialog in the original's screen pixels, 320x200 in the window; its font
## is in the files that are missing, so Godot's stands in.
const SCREEN := Vector2i(320, 200)
## Design choice: most of the screen's width, as the original's long dialogs.
const DIALOG_SIZE := Vector2i(280, 100)
const FONT_SIZE := 8
const TEXT_MARGIN := 8
## Design choice: room around a button's label when it is inverted.
const BUTTON_MARGIN := 2
## The original's palette 0, 4 and 15 (SDMAIN.PVS): BACK_COLOUR, BORDER_COLOUR
## and DIALOG_FNT_COLOUR in Dialog.
const BLACK := Color("000000")
const RED := Color("aa0000")
const WHITE := Color("ffffff")

## The picker's file filter. Without one, Godot 4.7's macOS picker throws before
## it reports the folder (validateFilename, godot_open_save_delegate.mm).
const ANY_FILE := "*.*"

signal _answered(browse: bool)
signal _picked(dir: String)


## The release in `dir`: WANTED, another's name, UNKNOWN, or "" without the
## original's files.
static func release(dir: String) -> String:
	if dir.is_empty() or dir == "true" or not FileAccess.file_exists(dir.path_join("GAME1.P3S")):
		return ""
	var game_pre := FileAccess.get_sha256(dir.path_join("GAME.PRE"))
	if game_pre == GAME_PRE_SHA256:
		return WANTED
	return OTHER_VERSIONS.get(game_pre, UNKNOWN)


## Why the game can't start with `dir`, for the log and a message box.
static func refusal(dir: String) -> String:
	var found := release(dir)
	if found.is_empty():
		return "%s No Stunts files are in %s." % [NEEDS, dir]
	return "%s %s holds %s." % [NEEDS, dir, found]


## False on the handheld, and where the system has no folder picker.
static func can_pick() -> bool:
	return not OS.has_feature("portmaster") and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)


## Says what is wrong with `dir` in the game window: true for Browse, false
## for Cancel.
func ask(dir: String, parent: Node) -> bool:
	var dialog := ConfirmationDialog.new()
	dialog.borderless = true
	# not exclusive: Godot drops a window's close request while it has an
	# exclusive child, and the game's X button must still quit
	dialog.exclusive = false
	# the box keeps DIALOG_SIZE; wrapped text would grow it to the screen
	dialog.wrap_controls = false
	var found := release(dir)
	dialog.dialog_text = MISSING % dir if found.is_empty() else WRONG % [dir, found]
	dialog.dialog_autowrap = true
	# a folder path is one long word, split where it meets the box's edge
	dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialog.ok_button_text = "Browse"
	dialog.get_label().add_theme_color_override("font_color", WHITE)
	dialog.confirmed.connect(_answered.emit.bind(true))
	dialog.canceled.connect(_answered.emit.bind(false))
	# the original's black screen behind its dialogs
	var backdrop := ColorRect.new()
	backdrop.color = BLACK
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(backdrop)
	parent.add_child(dialog)
	var window := parent.get_window()
	var fit := _fit.bind(dialog, window)
	dialog.show()
	window.size_changed.connect(fit)
	fit.call()
	# a click outside the dialog takes its keyboard focus; give it back
	window.focus_entered.connect(dialog.grab_focus)
	var browse: bool = await _answered
	window.size_changed.disconnect(fit)
	window.focus_entered.disconnect(dialog.grab_focus)
	dialog.queue_free()
	backdrop.queue_free()
	return browse


## Scales and centres the dialog to the window, on every resize.
static func _fit(dialog: ConfirmationDialog, window: Window) -> void:
	var unit := maxi(1, mini(window.size.x / SCREEN.x, window.size.y / SCREEN.y))
	dialog.add_theme_stylebox_override("panel", _box(BLACK, RED, unit, TEXT_MARGIN * unit))
	dialog.get_label().add_theme_font_size_override("font_size", FONT_SIZE * unit)
	for button in [dialog.get_ok_button(), dialog.get_cancel_button()]:
		_style_button(button, unit)
	dialog.size = DIALOG_SIZE * unit
	dialog.move_to_center()


## As the original's buttons: white on black, inverted when picked.
static func _style_button(button: Button, unit: int) -> void:
	button.add_theme_font_size_override("font_size", FONT_SIZE * unit)
	button.add_theme_stylebox_override("normal", _box(BLACK, BLACK, 0, BUTTON_MARGIN * unit))
	for state in ["hover", "pressed", "hover_pressed", "focus"]:
		button.add_theme_stylebox_override(state, _box(WHITE, WHITE, 0, BUTTON_MARGIN * unit))
	button.add_theme_color_override("font_color", WHITE)
	for state in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, BLACK)


static func _box(fill: Color, border: Color, border_width: int, margin: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_content_margin_all(margin)
	return box


## The folder the player picks, starting in the game's own; "" on cancel,
## null when the picker can't open.
func pick() -> Variant:
	var opened := DisplayServer.file_dialog_show("Choose the Broderbund Stunts 1.1 folder", LaunchFlags.app_dir(),
			"", false, DisplayServer.FILE_DIALOG_MODE_OPEN_DIR, PackedStringArray([ANY_FILE]), _on_picked)
	if opened != OK:
		push_warning("The folder picker did not open (error %d)." % opened)
		return null
	return await _picked


# deferred: Godot's docs don't promise the call comes after file_dialog_show
func _on_picked(status: bool, paths: PackedStringArray, _filter: int) -> void:
	_picked.emit.call_deferred(paths[0] if status and not paths.is_empty() else "")
