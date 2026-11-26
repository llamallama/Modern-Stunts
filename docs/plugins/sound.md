Covers: game/modding/sound_registry.gd, game/sim/sound_backend.gd (for backends)

# Sound

`game.sounds` (`SoundRegistry`) holds the game's sound as tables that plugins add to. With nothing
added, the sound is the original's: the AdLib or the MT-32, nothing mixed over them, and the
original's menu songs. Nothing on this page reaches the simulation.

Pass `info.id` as the owner. When a plugin is switched off, its sound cards, its listeners and its
playing sounds go with it.

`docs/plugin_examples/views_and_sound/` uses every part of this page.

## Sound cards

```gdscript
sounds.add_backend({"id": "silent", "label": "Silent", "make": func(_dir: String) -> SoundBackend: return Silent.new()}, info.id)
```

A backend is a sound card on the **Options** menu's **Sound card** button. Plugin cards come after
the game's own `"ad"` (AdLib) and `"mt"` (MT-32, present when its ROMs are). The button goes through
the cards that are available. The spec has these keys:

| Key | Value |
|---|---|
| `id` | Unique |
| `label` | The button's text. Default: the id |
| `make(data_dir) -> SoundBackend` | Makes the card for the game folder |
| `available() -> bool` | Optional: whether the player can pick the card now |

`add_backend` returns false, with a warning, without an `id` or `make`, or with a taken id.

The game saves the pick. It makes a plugin's card after the plugins are loaded, and the AdLib plays
until then. When the plugin is switched off, the game goes back to its own card.

A backend extends `SoundBackend` (`game/sim/sound_backend.gd`). It has `begin_race`, `tick` after
each tick, `end_race`, `stream()` for the player, and the songs, effects and notes. The menus wait
for a song's fade while `busy()` is true, with no time limit, and call `advance_timer_if_idle(seconds)`
each frame. A backend whose fade runs on the audio thread overrides it to move the fade on when
nothing pulls its stream. A backend whose `ok` is false gives the AdLib.

## Sound events

The race puts each tick's sounds in `RaceState.sound_events`, as `[kind, car, ...]`. After each tick,
every event goes to the listeners of its kind. That includes the original's kinds,
`RaceState.SOUND_CRASH` and `SOUND_HIT`. No event goes out while a replay is stopped or catching up.

```gdscript
sounds.on_event(RaceState.SOUND_CRASH, _crashed, info.id)
ping_kind = sounds.event_kind("views_and_sound.ping")
sounds.on_event(ping_kind, _pinged, info.id)

func _crashed(event: Array) -> void:
	game.sounds.play(beep, -6.0)
	game.sounds.play_effect(0x10, event[1])
```

- `event_kind(name)` gives a plugin's own kind. The same name gives the same number for the whole
  launch.
- `emit([kind, car, ...])` sends an event to its listeners at once. Call it from anywhere outside the
  tick: `race_frame`, a listener or a timer. Plugin events never enter the race's state, so they
  cannot change a replay.

## Playing sounds

- `play(stream, volume_db := 0.0, pitch := 1.0, owner := "") -> AudioStreamPlayer` plays a stream
  (from `load_sound`) over the game's sound, while the sound effects are on. It returns null when
  the sound does not play. The sound stops when its owner is switched off. The default owner is the
  plugin whose code runs now. At most 16 sounds play at once, and the oldest stops for a new one. The game
  frees the player when the sound ends. Keep the player only to pass it to the calls below.
- `stop(player, delay := 0.0)` stops a sound, and `fade_out(player, seconds := 0.1, delay := 0.0)`
  fades it out. `stop_looping(player)` lets a looping stream play on to its end. `playing(player)`
  says whether it still plays. `stop_all()` stops every sound. `set_volume(player, volume_db)`
  changes a playing sound's volume. `set_paused(player, on)` holds a sound where it is, or lets it
  go on from there.
- `play_effect(effect, car := 0) -> bool` plays one of the original's sound effects on a car's voice
  of the current card. `effect` is audio_unk3's number, as a hit or a landing plays it. It works only
  in a race.
- `note_on(channel, note, velocity := 100, instrument = null, seconds := 0.0) -> bool` and
  `note_off(channel, note)` play a note on the current card's own voice, also in the menus. On the
  AdLib, `channel` is 0 to 8 and `instrument` is an 11-byte operator patch. On the MT-32, `channel`
  is a MIDI channel 0 to 15 and `instrument` is a program. With `seconds` above 0, the note ends
  after that time. `game.sound_card` says which card is on.

`play_effect` and `note_on` return false while the sound effects are off, or when the card cannot
play the effect or the note.

## Music

```gdscript
player = game.sounds.play_music(load_sound("track.ogg"), 0.0, _ended)
```

`play_music(stream, volume_db := 0.0, ended := Callable(), owner := "") -> AudioStreamPlayer`
plays a stream as music. The music switch on the Options menu controls it, not the sound effects
switch. It does not count towards the 16 sounds. While the music is off, the stream waits,
paused, and it goes on when the music comes back on. `ended` runs, as the owner's code, when the
stream plays to its end, but not when it is stopped. `stop`, `fade_out`, `stop_looping`,
`playing`, `set_volume`, `set_paused` and `stop_all` take the player as they take a sound's. A
held stream stays held when the music switch comes on. The music stops
when its owner is switched off. It returns null without a stream. `game/plugins/jukebox/` plays its radio with it.

## The menu song

The `menu_song` filter hook gets each menu song as `{song, voice, part, stream, volume_db}`.
Return other names to play another song of the game files, such as a plugin's own `.KMS`. A song file over 384 KB is refused with a warning. Or set
`stream` to an AudioStream. It then plays looped in the card's place while the music is on, at
`volume_db`, which is 0 by default:

```gdscript
func _menu_song(song: Dictionary) -> Dictionary:
	if song["part"] == "TITL" and FileAccess.file_exists(path("title.ogg")):
		var out := song.duplicate()
		out["stream"] = load_sound("title.ogg")
		return out
	return song
```

A key that the result leaves out keeps its value. `game.sounds.set_song_volume(volume_db)` changes
the volume of a stream that plays as the menu song. It does nothing to the card's own song. When a plugin with this hook is switched on or off,
the menu song starts again, so the player hears the change at once. The song also starts again when
a plugin that loads, unloads or fails has a game file layer with the playing song's `.KMS` file.
`game/plugins/quiet_intro/` patches `SKIDTITL.KMS` this way and joins no hook.
