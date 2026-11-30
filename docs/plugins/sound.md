Covers: game/modding/api/sound_api.gd, game/modding/sound_registry.gd, game/sim/sound_backend.gd (for sound cards)

# Sound

Your plugin reaches the game's sound through its `sound` group. With no plugin, the sound is the
original's: the AdLib or the MT-32 with nothing mixed over it, and the original's menu songs. Nothing
on this page reaches the simulation.

Switching the plugin off stops its sounds, music, and notes. It also removes its sound cards and
listeners.

[docs/plugin_examples/sound/](../plugin_examples/sound/) rings a bell on each crash.

## Sound cards

A sound card is a choice on the **Options** menu's **Sound card** button. Add one with
`sound.add_card(card_id, spec)`:

```gdscript
sound.add_card("silent", {"label": "Silent", "make": func() -> SoundBackend: return Silent.new()})
```

### The game's own cards

| Id | Card | Available |
|---|---|---|
| `"ad"` | AdLib | Always |
| `"mt"` | MT-32 | When its ROMs are present |

Plugin cards come after these. The button steps through the cards that are available now.
`sound.card()` returns the id of the card in use.

### The card spec

| Key | Value |
|---|---|
| `label` | The button's text. The default is the id. |
| `make() -> SoundBackend` | Makes the card. A card reads the game's files through `game_files`. |
| `available() -> bool` | Optional. Whether the player can pick the card now. |

`add_card` returns false, with a warning, for an empty or taken id and for a spec without `make`.

### When the game makes the card

These rules decide which card plays:

- The game saves the player's pick.
- At launch, the AdLib plays until the plugins are loaded. Then the game makes the saved plugin card.
- When the card's plugin is switched off, the game goes back to its own card.
- When `make` gives no card, or a card whose `ok` is false, the AdLib plays.

### Write a card

A card extends `SoundBackend` (`game/sim/sound_backend.gd`). Its `ok` must be true when `make`
returns it, or the AdLib plays instead. It overrides these methods:

| Method | Called |
|---|---|
| `begin_race(race)` | When a race starts |
| `tick(race)` | After each tick |
| `end_race()` | When a race ends |
| `set_stopped(on)` | When a replay stops or goes on. While stopped, the cars are silent and catch-up ticks make no sound. |
| `stream() -> AudioStream` | For the stream that the game's player plays. A card without one returns null. |
| `started(playback)`, `stopped()` | When that player starts and stops |
| `play_song(song, voice, part)`, `stop_song()` | For a menu song |
| `song_loaded() -> bool` | To learn whether a menu song is loaded |
| `busy() -> bool` | While true, the menus wait for a song's fade, with no time limit |
| `advance_timer_if_idle(seconds)` | Each frame while `busy()` is true |
| `play_effect(effect, car)` | For `sound.play_effect` |
| `note_on(channel, note, velocity, instrument)`, `note_off(channel, note)` | For `sound.note_on` and `sound.note_off` |
| `toggle_music() -> int`, `toggle_effects() -> int` | To switch the music or the sound effects. Each returns 1 when it is now on. |

A card whose fade runs on the audio thread overrides `advance_timer_if_idle` to move the fade on
when nothing pulls its stream.

## Sound events

Each tick, the race puts its sounds in a list of events. Each event is an Array
`[number, car, ...]`. After each tick, every event goes to the listeners of its number.

The original's events are these:

| Number | Event | Items |
|---|---|---|
| `RaceState.SOUND_CRASH` | A crash | `[number, car]` |
| `RaceState.SOUND_HIT` | A wall hit or a hard landing | `[number, car, effect]` |

No event goes out while a replay is stopped or catching up.

### Listen to events

```gdscript
# docs/plugin_examples/sound/main.gd, shortened
func _plugin_loaded() -> void:
	_bell = _falling_tone()
	sound.add_listener(RaceState.SOUND_CRASH, _crashed)

func _crashed(event: Array) -> void:
	var handle := sound.play(_bell, 0.0, 1.0 if event[1] == 0 else OPPONENT_PITCH)
	sound.fade_out(handle, SECONDS / 2, SECONDS / 2)
```

`add_listener(number, fn)` returns false, with a warning, for a number that no event has.

### Your own events

| Call | Does |
|---|---|
| `event_number(event_id)` | Returns your event's number. The same id gives the same number for the whole launch. |
| `emit([number, car, ...])` | Sends an event to its listeners at once |

```gdscript
_ping = sound.event_number("sample.ping")
sound.add_listener(_ping, _pinged)
sound.emit([_ping, 0])
```

- `emit` refuses a number that `event_number` did not give.
- Call `emit` from view code, such as `race_frame` or a timer, or from a `sim_event` listener, which runs after the tick.
- Plugin events never enter the race's state, so they cannot change a replay.

## Play sounds

`play(stream, volume_db := 0.0, pitch := 1.0)` plays a stream over the game's sound while the sound
effects are on. Load the stream with `files.load_sound` ([data-and-services.md](data-and-services.md)).
`play` returns a handle. It returns -1 for a null stream, and while the sound effects are off.

At most 16 sounds play at once. The oldest stops for a new one.

### Handle calls

| Call | Does |
|---|---|
| `playing(handle)` | True while the sound plays. Music that waits for the music switch counts. |
| `stop(handle, delay := 0.0)` | Stops it after `delay` seconds, with no fade |
| `fade_out(handle, seconds, delay := 0.0)` | Fades it out over `seconds`, above 0, after `delay` |
| `set_paused(handle, on)` | Holds it where it is, or lets it go on |
| `set_volume(handle, volume_db)` | Changes its volume. A fade under way goes on from it. |
| `stop_looping(handle)` | Lets a looping stream play on to its end |

The handle calls follow these rules:

- Each call takes a handle that `play` or `play_music` gave your plugin. It refuses any other handle.
- A `delay` below 0 is refused.
- For a sound that has ended, and for the handle -1, the calls return true. `playing` returns false.

### The card's own voices

These calls play through the sound card itself:

| Call | Does |
|---|---|
| `play_effect(car, effect)` | Plays one of the original's sound effects on a car's voice |
| `note_on(channel, note, velocity := 100, instrument = null, seconds := 0.0)` | Plays a note on the card, also in the menus |
| `note_off(channel, note)` | Ends a note that your plugin started |

`play_effect` takes the effect number of a `SOUND_HIT` event, as a hit or a landing plays it. It
returns false in these cases:

- Outside a race.
- In a replay.
- For a car the race does not have.
- While the sound effects are off.

The `channel` and `instrument` of `note_on` depend on the card:

| Card | `channel` | `instrument` |
|---|---|---|
| AdLib | 0 to 8 | An 11-byte operator patch |
| MT-32 | A MIDI channel, 0 to 15 | A program |

With `seconds` above 0, the note ends after that time. `note_on` returns false for a note the card
cannot play, and while the sound effects are off.

## Music

```gdscript
_radio = sound.play_music(files.load_sound("track.ogg"), 0.0, _ended)
```

`play_music(stream, volume_db := 0.0, ended := Callable())` plays a stream as music. It returns the
handle, or -1 for a null stream. The handle calls work on it as on a sound. Music follows these
rules:

- The Options menu's music switch controls it, not the sound effects switch.
- It does not count towards the 16 sounds.
- While the music is off, the stream waits, paused. It goes on when the music comes back on.
- A stream held with `set_paused` stays held when the music comes on.
- `ended` runs, as your plugin's code, when the stream plays to its end. It does not run when the
  stream is stopped.

`game/plugins/jukebox/` plays its radio this way.

## The menu song

The `menu_song` filter hook gets each menu song as a Dictionary:

| Key | Value |
|---|---|
| `song`, `voice`, `part` | The names of the song in the game files |
| `stream` | null, or an AudioStream to play instead |
| `volume_db` | The stream's volume, 0 by default |

A key that the result leaves out keeps its value. The hook can change the song in two ways:

- Return other names, to play another song of the game files, such as a plugin's own `.KMS`. A song
  file over 384 KB is refused with a warning.
- Set `stream` to an AudioStream. It then plays looped in the card's place while the music is on,
  at `volume_db`.

```gdscript
func _menu_song(song: Dictionary) -> Dictionary:
	if song["part"] == "TITL" and files.has("title.ogg"):
		var out := song.duplicate()
		out["stream"] = files.load_sound("title.ogg")
		return out
	return song
```

`sound.set_song_volume(volume_db)` changes the volume of a stream that your filter gave, while it
plays. It returns false while none of your songs plays. It does nothing to the card's own song.

### When the menu song starts again

The menu song starts again, so the player hears the change at once, in these cases:

- A plugin with the `menu_song` hook is switched on, switched off, or fails.
- A plugin that loads, unloads, or fails has a game file layer with the playing song's `.KMS` file.

`game/plugins/quiet_intro/` patches `SKIDTITL.KMS` the second way and joins no hook.
