# Modern Stunts

[![Modern Stunts](website/shots/banner.png)](https://modernstunts.com/)

Modern Stunts is Stunts, the 1990 racing game by Distinctive Software and Broderbund, ported to Godot 4.7 from the original's machine code. Races and replays match the DOS game on every tick. Watch the trailer at [modernstunts.com](https://modernstunts.com/).

## New in Stunts

- **HD pictures.** The game draws at your window's resolution. The menus, portraits and horizons have sharper pictures.
- **Split screen.** Two players race side by side on one screen.
- **Plugins.** A plugin can change the physics, cameras, sound, menus and track pieces. Fifteen ship with the game.
- **Controllers.** PlayStation, Xbox, Switch and Steam Deck controllers work without setup, and they rumble.
- **Analog driving.** The stick steers, and the triggers press the accelerator and brake part of the way.
- **Your own music.** Your MP3 and Ogg files replace the menu songs and play as a radio in races.
- **More cars.** Custom cars in 3SH or H3D format go in the car menu after the original's 32 cars. A custom car's own needle colour shows on its dashboard.

| Split screen | The Plugins page |
|---|---|
| ![Two cars racing side by side in split screen](website/shots/split-screen.webp) | ![The Plugins page, with each plugin switched on or off](website/shots/plugins-page.webp) |

## Quick start

Download the file for your system from the [releases page](https://github.com/llamallama/Modern-Stunts/releases), and extract it.

| System | File | To run it |
|---|---|---|
| Linux | `stunts-appimage.tar.gz` | Open `Modern-Stunts-x86_64.AppImage` in the `Modern Stunts` folder. |
| Linux | `stunts-linux.tar.gz` | Run `modern-stunts` in the `Modern Stunts` folder. |
| macOS 26 or later | `stunts-macos.zip` | Open `Modern Stunts.app` in the `Modern Stunts` folder. |
| Windows | `stunts-windows.zip` | Run `modern-stunts.exe` in the `Modern Stunts` folder. |
| ARM handheld | `stunts-portmaster.zip` | Put `modernstunts` in the handheld's `ports` folder. Put `Modern Stunts.sh` in the folder the Ports menu lists, `ROMS/Ports` on muOS. It needs PortMaster and is tested only on muOS. |

The game comes with these folders beside it:

| Folder | What goes in it |
|---|---|
| `stunts` | The files from your own copy of Broderbund Stunts 1.1, and any extra cars and tracks |
| `roms` | MT-32 control and PCM ROMs read from your own Roland MT-32 or CM-32L |
| `music/menus` | Songs named `title`, `menu`, `victory` or `gameover`, which replace those songs |
| `music/radio` | Songs for the radio in races |
| `plugins` | Plugins you add |

Modern Stunts ships none of the original's files. Without a Stunts 1.1 folder beside it, the game asks you to pick one and remembers it. The handheld port quits instead. The game refuses files from any other version, such as Stunts 1.0 or 4D Sports Driving. The game plays MT-32 sound when it finds your ROMs, and AdLib sound otherwise. You can switch between them in the **Options** menu.

Settings and logs go in the user folder:

| System | User folder |
|---|---|
| Linux | `~/.local/share/Modern Stunts/` |
| macOS | `~/Library/Application Support/Modern Stunts/` |
| Windows | `%APPDATA%\Modern Stunts\` |

## Controls

The controls are the original's. On the **Controls** pages under **Options**, you can rebind every action for each player, plugin actions included. You can also switch each kind of rumble on or off there. F11 switches full screen.

The tables name buttons as on a PlayStation controller. Other controllers use the button in the same place.

| Action | Keyboard | Controller |
|---|---|---|
| Accelerate and brake | Up and Down | R2 and L2 |
| Steer | Left and Right | Left stick |
| Shift up and down | Space and Enter | R1 and L1 |
| End the drive | Esc | Options |
| Next camera | C | Circle |
| Pick a camera | F1 to F4 | |
| Dashboard on or off | D | Share or Create |
| Follow the opponent | T | R3 |

Plugins add these keys:

| Plugin | Action | Player 1 | Player 2 | Controller |
|---|---|---|---|---|
| Boost | Boost | Shift | M | Cross |
| Respawn | Respawn | Tab | H | Triangle |
| Rewind | Rewind (held) | Q | | Square |
| Jukebox | Next and previous radio song | N and B | | Right stick right and left |
| Chase cameras | Near and medium camera | F2 and F3 | | |
| Split screen | Drive | | I, J, K, and L | R2, L2, and left stick |
| Split screen | Shift up and down | | U and O | R1 and L1 |
| Split screen | Next camera | | P | Circle |
| Split screen | Dashboard | | ; | Share or Create |
| Split screen | Follow the other car | | ' | R3 |

## Plugins

The **Plugins** page under **Options** switches each plugin on or off while the game runs. A plugin you add starts switched off. A plugin has the same access to your files as the game, so install only plugins you trust.

A track that uses plugins gets a `.TRX` file beside it. A replay that uses plugins gets an `.RPX` file. The original still opens both.

Analog controls, Boost, Respawn, Reverse and Split screen change the race. They start off. The high score table lists times raced with them separately, in pink.

| Plugin | What it does |
|---|---|
| Wide dashboard | Fills the sides of a wide window beside the cockpit dashboard. |
| Minimap | Draws a small map of the track in a corner of the race. |
| Boost | Every stunt fills a meter, and the boost key spends it. |
| Analog controls | The stick steers, and the triggers press the accelerator and brake part of the way. |
| Split screen | A friend races as **Player 2**, which you pick on the opponent menu. Player 2 drives with the keys above or a second controller. |
| Quiet intro | Silences the stuck high note in the MT-32 title song. |
| Jukebox | Plays its own menu songs and a radio in races. Your songs in `music` replace them. |
| Path indicator | Marks the next road tile to reach after a spin, a crash or a wrong turn. |
| Chase cameras | Replaces the tracking and chase cameras with two that trail behind the car. |
| Shadows | Casts shadows from a fixed sun onto the track, the cars and the grass. Shadows on lakes lie under the water and look bent. |
| Baked shadows | Casts the same shadows on handheld GPUs. The first race on a track takes a few seconds longer. |
| Textures | Adds light and dark flecks to the asphalt, crumbs to the dirt, blades to the grass, and waves to the lakes. Ice gets grit, or cracks where it is over water. These textures fade out with distance. Lines mark the road's sides beside grass and water, and on banks and ramps. The sky shades from pale at the horizon to deep blue overhead. |
| Respawn | The respawn key puts your car back on the last road tile you reached. Three seconds after a crash, the car goes back on the road. |
| Reverse | Hold brake when stopped to shift into reverse and drive backwards. Accelerate shifts back into 1st. |
| Rewind | Hold the rewind key to run the race backwards. Let go to drive on from there. The run can still set a high score. Two-player races have no rewind. Ported from [Chocolate Stunts](https://commonloon102.github.io/restunts-bb11/). |

## Accuracy

Modern Stunts ports each of the original's routines from its machine code. A check plays 6907 replays that [Chocolate Stunts](https://commonloon102.github.io/restunts-bb11/) collected. On every tick, it compares the game's state with the original's. The original's states come from [restunts4d-oracles](https://github.com/CommonLoon102/restunts4d-oracles) by CommonLoon102. A second check makes the same edits in both games' track editors and compares every pixel of the screens. The original runs under DOSBox.

## Working on the game

[docs/development.md](docs/development.md) covers building, debugging, and the regression checks. [docs/flags.md](docs/flags.md) lists the command-line flags. To write a plugin, start from the guide in `docs/plugins/` and the examples in `docs/plugin_examples/`. [PROGRESS.md](PROGRESS.md) lists every feature, and [docs/formats.md](docs/formats.md) describes the file formats.

## Credits

The sharper menu backgrounds, opponent portraits, and horizons come from [Chocolate Stunts](https://commonloon102.github.io/restunts-bb11/) by CommonLoon102. The pictures are in `game/assets/updated_graphics/`. The method that draws the horizon at any tilt also comes from Chocolate Stunts.

The menu songs are the [PlayStunts](https://playstunts.com/) project's Suno arrangements of the original game's music. PlayStunts gives no license for them.

[THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt) holds the licenses of the engine, libraries and music the game includes, and it names each track and its source. Release builds ship it beside the game.
