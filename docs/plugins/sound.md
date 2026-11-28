Covers: game/modding/api/sound_api.gd, game/modding/sound_registry.gd, game/sim/sound_backend.gd (for sound cards)

# Sound

Your plugin reaches the game's sound through its `sound` group. With no plugin, the sound is the
original's: the AdLib or the MT-32, nothing mixed over them, and the original's menu songs. Nothing
on this page reaches the simulation.

Switching the plugin off stops its sounds, music and notes, and removes its sound cards and
listeners.

`docs/plugin_examples/sound/` rings a bell on each crash.

## Sound cards

```gdscript
sound.add_card("silent", {"label": "Silent", "make": func() -> SoundBackend: return Silent.new()})
```

A sound card is a choice on the **Options** menu's **Sound card** button. Plugin cards come after
the game's own `"ad"` (AdLib) and `"mt"` (MT-32, present when its ROMs are). The button goes through
the cards that are available. The spec has these keys:

| Key | Value |
|---|---|
| `label` | The button's text. Default: the id |
| `make() -> SoundBackend` | Makes the card. It reads the game's files through `game_files` |
| `available() -> bool` | Optional: whether the player can pick the card now |

`add_card` refuses an empty or taken id, and a spec without `make`.

The game saves the pick. It makes a plugin's card after the plugins are loaded, and the AdLib plays
until then. When the plugin is switched off, the game goes back to its own card. `sound.card()`
gives the id of the card in use.

A card extends `SoundBackend` (`game/sim/sound_backend.gd`). It has `begin_race`, `tick` after
each tick, `end_race`, `stream()` for the player, and the songs, effects and notes. The menus wait
for a song's fade while `busy()` is true, with no time limit, and call `advance_timer_if_idle(seconds)`
each frame. A card whose fade runs on the audio thread overrides it to move the fade on when
nothing pulls its stream. A card whose `ok` is false gives the AdLib.

## Sound events

The race puts each tick's sounds in a list of events, each an Array `[number, car, ...]`. After each
tick, every event goes to the listeners of its number. That includes the original's events,
`RaceState.SOUND_CRASH` and `SOUND_HIT`. No event goes out while a replay is stopped or catching up.

```gdscript
func _plugin_loaded() -> void:
	sound.add_listener(RaceState.SOUND_CRASH, _crashed)
	_ping = sound.event_number("sample.ping")
	sound.add_listener(_ping, _pinged)

func _crashed(event: Array) -> void:
	sound.play(_beep, -6.0)
	sound.play_effect(event[1], 0x10)
```

- `event_number(event_id)` gives a plugin's own event number. The same id gives the same number for
  the whole launch.
- `add_listener(number, fn)` refuses a number that no event has.
- `emit([number, car, ...])` sends an event to its listeners at once. It refuses a number that
  `event_number` did not give. Call it from anywhere outside the tick: `race_frame`, a listener or a
  timer. Plugin events never enter the race's state, so they cannot change a replay.

## Playing sounds

`play(stream, volume_db := 0.0, pitch := 1.0)` plays a stream, from `files.load_sound`, over the
game's sound while the sound effects are on. It returns a handle, or -1 for a null stream and while
the sound effects are off. At most 16 sounds play at once, and the oldest stops for a new one.

The handle calls take a handle that `play` or `play_music` gave your plugin. They refuse another
plugin's handle. A sound that has ended, and the handle -1, give true, and `playing` false:

| Call | Does |
|---|---|
| `playing(handle)` | True while the sound plays, or waits for the music switch |
| `stop(handle, delay := 0.0)` | Stops it after `delay` seconds, with no fade |
| `fade_out(handle, seconds, delay := 0.0)` | Fades it out over `seconds`, above 0, after `delay` |
| `set_paused(handle, on)` | Holds it where it is, or lets it go on |
| `set_volume(handle, volume_db)` | Changes its volume; a fade under way goes on from it |
| `stop_looping(handle)` | Lets a looping stream play on to its end |

The card's own voices play through two more calls:

- `play_effect(car, effect)` plays one of the original's sound effects on a car's voice. `effect` is
  audio_unk3's number, as a hit or a landing plays it. It gives false outside a race, in a replay,
  for no car, and with the effects off.
- `note_on(channel, note, velocity := 100, instrument = null, seconds := 0.0)` plays a note on the
  card's own voice, also in the menus. On the AdLib, `channel` is 0 to 8 and `instrument` is an
  11-byte operator patch. On the MT-32, `channel` is a MIDI channel 0 to 15 and `instrument` is a
  program. With `seconds` above 0, the note ends after that time. It gives false for a note the card
  cannot play, and with the effects off. `note_off(channel, note)` ends a note that your plugin
  started.

## Music

```gdscript
_radio = sound.play_music(files.load_sound("track.ogg"), 0.0, _ended)
```

`play_music(stream, volume_db := 0.0, ended := Callable())` plays a stream as music and returns its
handle, -1 for a null stream. The Options menu's music switch controls it, not the sound effects
switch, and it does not count towards the 16 sounds. While the music is off, the stream waits,
paused, and it goes on when the music comes back on. A stream held with `set_paused` stays held when
the music comes on. `ended` runs, as your plugin's code, when the stream plays to its end, but not
when it is stopped. The handle calls work on it as on a sound. `game/plugins/jukebox/` plays its
radio this way.

## The menu song

The `menu_song` filter hook gets each menu song as `{song, voice, part, stream, volume_db}`.
Return other names to play another song of the game files, such as a plugin's own `.KMS`. A song
file over 384 KB is refused with a warning. Or set `stream` to an AudioStream. It then plays looped
in the card's place while the music is on, at `volume_db`, which is 0 by default:

```gdscript
func _menu_song(song: Dictionary) -> Dictionary:
	if song["part"] == "TITL" and files.has("title.ogg"):
		var out := song.duplicate()
		out["stream"] = files.load_sound("title.ogg")
		return out
	return song
```

A key that the result leaves out keeps its value. `sound.set_song_volume(volume_db)` changes the
volume of a stream that your filter gave, while it plays. It gives false while none of your songs
plays, and does nothing to the card's own song.

When a plugin with this hook is switched on or off, the menu song starts again, so the player hears
the change at once. The song also starts again when a plugin that loads, unloads or fails has a game
file layer with the playing song's `.KMS` file. `game/plugins/quiet_intro/` patches `SKIDTITL.KMS`
this way and joins no hook.
