Covers: game/modding/sound_registry.gd, game/sim/sound_backend.gd (for backends)

# Sound

`game.sounds` (`SoundRegistry`) is the game's sound as tables plugins add to. With nothing added the
sound is the original's: the AdLib or the MT-32, nothing mixed over them, the original's menu songs.
Nothing here reaches the simulation. Pass `info.id` as the owner; a plugin switched off takes its sound
cards, listeners and playing sounds with it.

`docs/plugin_examples/views_and_sound/` uses every part of this page.

## Sound cards

```gdscript
sounds.add_backend({"id": "silent", "label": "Silent", "make": func(_dir: String) -> SoundBackend: return Silent.new()}, info.id)
```

A backend is a sound card on the Options menu's Sound card button, after the game's own `"ad"`
(AdLib) and `"mt"` (MT-32, there with its ROMs). Keys: `id` (unique), `label`, `make(data_dir) ->
SoundBackend`, and optional `available() -> bool` (whether it can be picked now). The button cycles
through the cards that are available. The pick is saved; a plugin's card is made once the plugins are
loaded (the AdLib plays until then), and the game goes back to its own card when the plugin is
switched off. A backend extends `SoundBackend` (game/sim/sound_backend.gd): `begin_race`, `tick` after
each tick, `end_race`, `stream()` for the player, and the songs, effects and notes. One whose `ok` is
false gives the AdLib.

## Sound events

The race puts its sounds of each tick in `RaceState.sound_events` (`[kind, car, ...]`). After each tick
every event goes to the listeners of its kind, the original's kinds (`RaceState.SOUND_CRASH`,
`SOUND_HIT`) too, but not while a replay is stopped or catching up:

```gdscript
sounds.on_event(RaceState.SOUND_CRASH, _crashed, info.id)
ping_kind = sounds.event_kind("views_and_sound.ping")
sounds.on_event(ping_kind, _pinged, info.id)

func _crashed(event: Array) -> void:
	game.sounds.play(beep, -6.0)
	game.sounds.play_effect(0x10, event[1])
```

`event_kind(name)` gives a plugin's own kind (the same number for the same name all launch).
`emit([kind, car, ...])` sends an event to its listeners at once, from anywhere outside the tick
(`race_frame`, a listener, a timer). Plugin events never enter the race's state, so they cannot change
a replay.

## Playing sounds

- `play(stream, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer`: a stream (from `load_sound`)
  over the game's sound, while the sound effects are on; null when it does not play. At most 16 play at
  once; the oldest stops for a new one. The player is freed when the sound ends, so keep it only to
  pass to the calls below.
- `stop(player, delay := 0.0)`, `fade_out(player, seconds := 0.1, delay := 0.0)`,
  `stop_looping(player)` (a looping stream plays on to its end), `playing(player)`, `stop_all()`.
- `play_effect(effect, car := 0) -> bool`: one of the original's sound effects (audio_unk3's number, as
  a hit or a landing plays it) on a car's voice of the current card. Races only.
- `note_on(channel, note, velocity := 100, instrument = null, seconds := 0.0) -> bool` and
  `note_off(channel, note)`: a note on the current card's own voice, in the menus too. On the AdLib
  `channel` is 0-8 and `instrument` an 11-byte operator patch; on the MT-32 a MIDI channel 0-15 and a
  program. `game.sound_card` says which card is on.

## The menu song

The `menu_song` FILTER hook gets each menu song as `{song, voice, part, stream}`. Return other names
(another song of the game files, a plugin's own `.KMS` among them) or set `stream` to an AudioStream,
which then plays looped in the card's place on the music switch:

```gdscript
func _menu_song(song: Dictionary) -> Dictionary:
	if song["part"] == "TITL" and FileAccess.file_exists(path("title.ogg")):
		var out := song.duplicate()
		out["stream"] = load_sound("title.ogg")
		return out
	return song
```

A key left out of the result keeps its value. When a plugin with this hook is switched on or off, the
menu song starts again, so the change is heard at once; `game/plugins/quiet_intro/` joins the hook
only for that.
