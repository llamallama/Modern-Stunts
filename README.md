# Modern Stunts

[![Modern Stunts](website/shots/banner.png)](https://modernstunts.com/)

**In glorious HD. Make it yours. Bring a friend.**

Modern Stunts is Stunts, the 1990 racing game by Distinctive Software and Broderbund, ported to Godot 4.7 from the original's machine code. Races and replays play out exactly as in DOS. Watch the trailer at [modernstunts.com](https://modernstunts.com/).

## New in Stunts

- **Split screen.** Two players race side by side on one screen, a first for Stunts.
- **Plugins.** A plugin can change the physics, cameras, sound, menus and track pieces. Eleven ship with the game.
- **Controllers.** PlayStation, Xbox, Switch and Steam Deck controllers work without setup, with rumble.
- **Analog driving.** The stick steers, and the triggers press the throttle and brake part of the way.
- **Your own music.** Your MP3 and Ogg files replace the menu songs and play as a radio in races.

| Split screen | The Plugins page |
|---|---|
| ![Two cars racing side by side in split screen](website/shots/split-screen.webp) | ![The Plugins page, with each plugin switched on or off](website/shots/plugins-page.webp) |

## Quick start

Download the file for your system from the [releases page](https://github.com/llamallama/Modern-Stunts/releases). It comes with empty folders beside the game and a `README.TXT` that explains them. Put the files from your own copy of Stunts 1.1 in `stunts`, with any extra cars and tracks. `roms` holds your MT-32 ROMs, `music/menus` and `music/radio` your songs, and `plugins` the plugins you add.

| System | File | Your folders | To run it |
|---|---|---|---|
| Linux | `stunts-appimage.tar.gz` | in the `Modern Stunts` folder | Extract it and open `Modern-Stunts-x86_64.AppImage` in the `Modern Stunts` folder. |
| Linux | `stunts-linux.tar.gz` | in the `Modern Stunts` folder | Extract it and run `modern-stunts` in the `Modern Stunts` folder. |
| macOS | `stunts-macos.zip` | in the `Modern Stunts` folder | Unzip it and open `Modern Stunts.app` in the `Modern Stunts` folder. |
| Windows | `stunts-windows.zip` | in the `Modern Stunts` folder | Extract it and run `modern-stunts.exe` in the `Modern Stunts` folder. |
| ARM handheld | `stunts-portmaster.zip` | in the `modernstunts` folder | Extract it. Put `modernstunts` in the handheld's `ports` folder. Put `Modern Stunts.sh` in the folder that the Ports menu lists, which is `ROMS/Ports` on muOS. Start it from Ports. It needs PortMaster, and it is tested only on muOS. |

## Accuracy

Modern Stunts ports the original's routines one by one from its machine code, so races and replays play out as they did in DOS. A check confirms it on 6907 replays that the [Chocolate Stunts](https://commonloon102.github.io/restunts-bb11/) project collected. On every tick of every replay, it compares the game's state with the original's state at that tick, from [restunts4d-oracles](https://github.com/CommonLoon102/restunts4d-oracles) by CommonLoon102. All 6907 replays must match on every tick. They must also match with the plugin system running and no plugin switched on.

A second check covers the track editor. It runs the same scripted edits in the original under DOSBox and in Modern Stunts, and each screen must match the original's pixel for pixel. [docs/tools.md](docs/tools.md) describes both checks.

## What it adds

### Pictures

- The game draws at the window's resolution, with no pixelation and no detail levels.
- Cars follow Chocolate Stunts' drawing rules.
- Menu backgrounds, opponent portraits, and horizons are Chocolate Stunts' AI-upscaled versions.
- The horizon stays in view at any tilt.

### Sound

AdLib sound comes from an emulated YM3812 chip. MT-32 sound comes from Munt, with your own ROMs. The game starts with the MT-32 when it finds your ROMs, and with the AdLib otherwise. You can swap the two in the **Options** menu while the game runs.

### Game controllers

These controllers work without setup:

- PlayStation 4 and PlayStation 5
- Xbox 360, Xbox One, Xbox Series, and Xbox Elite
- Switch Pro, Switch 2 Pro, and Joy-Con
- Steam Deck, Stadia, Amazon Luna, and NVIDIA Shield

Other controllers work as a plain controller.

To type a name with a controller, press up or down to change the letter. Press left or right to move between letters. Past the end of the name, the last letter shows faintly. Up and down start from it, and right keeps it. Square deletes the letter before the cursor. In the Save dialogs, R1 moves from the name to the folder. In the Load dialogs, up stops at the first file, so the folder field stays closed.

A controller rumbles at walls, hard landings, skids, dirt and grass, crashes, water, and the finish. The **Controls** page switches each kind on or off. On a PortMaster handheld whose motor can only switch on and off, the game switches the motor on and off quickly, at a different beat and strength for each kind of rumble. A PlayStation controller's light shows your car's colour in races and on the car menu.

### Controls you can change

You can bind every action to new keys and controller buttons, plugin actions included. **Options** has a **Controls** page for each player, with keys and buttons side by side.

### Window and frame counter

| Setting | Where |
|---|---|
| Full screen or window | F11, or the **Graphics** page under **Options**. You can rebind F11. |
| Frames per second, in the top left corner | The **Graphics** page under **Options**. The counter shows in races and in the menus. |

### Saved settings

The game keeps these settings between launches, in `settings.cfg` in the [user folder](#user-folder):

- music and sound effects
- the sound card
- the window mode and size
- the frame counter
- your bindings, rumble, and lights
- which plugins are on, and their settings

### Custom cars

The original has a limit of 32 cars. Modern Stunts adds custom cars in 3SH or H3D format from a `cars/` folder to the car menu, after the original's cars. Put them in the `stunts` folder. Two custom cars come with the game: the Chevrolet S10 Blazer and the Grand Am. A car in the `stunts` folder replaces a packed-in car with the same ID.

### Plugins

A plugin can add menus, views, cameras, sounds, cars, physics hooks, and track pieces. The **Plugins** page under **Options** switches each plugin on or off while the game runs.

A track that uses plugins gets a `.TRX` file beside it. A replay that uses plugins gets an `.RPX` file. The original can still open both. When a replay needs other plugins, the game offers to switch them and play.

<details>
<summary>Shipped plugins</summary>

## Shipped plugins

The game ships with eleven plugins. Analog controls, Boost, Respawn and Split screen change the race, so times raced with one on go in a separate file. The high score table shows them in pink. Those four start off. The other seven start on. The **Plugins** page switches each one on or off.

### Wide dashboard

Wide dashboard fills the window's sides beside the cockpit dashboard. The in-race **Display Options** pick how it fills them, or turn it off. When every screen is 4:3 or narrower, it switches itself off and leaves the Plugins page.

### Minimap

Minimap draws a small map of the track in a corner of the race, with your car and the opponent. After a spin, a crash, or a wrong turn, the map flashes the next stretch of road to reach. The map stays hidden in replays.

Its settings pick the corner, the size, and whether the map turns with the car. They can also hide the opponent or the flashing stretch.

### Boost

Every stunt fills a boost meter. Hold the boost key to spend it. While you boost, the view shakes and blurs, and the controller rumbles.

A respawn takes back what you earned after the place it returns you to. The settings pick the boost's strength, the meter's length, and the reward per stunt.

### Analog controls

With Analog controls, the wheel follows the stick. The triggers press the accelerator and the brake part of the way. The settings switch the steering and the pedals separately, and set each player's dead zones.

### Split screen

Split screen lets you race a friend side by side. Pick **Player 2** on the opponent menu. Player 2 drives with the keys in [Plugin keys](#plugin-keys) or with a second controller. A setting picks Player 2's gears. Each player can switch each kind of rumble on the **Controls** page.

### Quiet intro

Quiet intro silences the stuck high note in the title song on the MT-32.

### Jukebox

Jukebox plays new menu songs and a radio in races. It comes with its own menu songs, and your MP3 and Ogg files replace them. The radio plays only your songs. Yours go in two folders in a `music` folder beside the game, next to `stunts`:

| Folder | What it holds |
|---|---|
| `music/menus/` | A file named `title`, `menu`, `victory`, or `gameover` replaces that song. |
| `music/radio/` | Songs for races, played in name order or shuffled. |

A menu song with no file of its name in `menus/` plays the jukebox's own. While `radio/` holds no song, races have no radio. Each race loops one song until you press N or B.

The settings set the menu songs' volume, the radio's volume, and the radio's order.

The game's user folder is in a different place on each system:

| System | User folder |
|---|---|
| Linux | `~/.local/share/Modern Stunts/` |
| Windows | `%APPDATA%\Modern Stunts\` |
| macOS | `~/Library/Application Support/Modern Stunts/` |

### Path indicator

After a spin, a crash, or a wrong turn, Path indicator marks the next road tile you need to reach. The tile glows under a small arrow until you get there. The mark stays hidden in replays.

The settings can turn the arrow off. They can also keep a faint glow on that tile all the time.

### Chase cameras

Chase cameras gives you two cameras that trail behind the car: near and medium. They take the place of the tracking and chase cameras. They swing out in turns and drop back as you speed up.

C goes through the cameras. F2 picks near, and F3 picks medium. The chase cameras and the TV camera start without the dashboard, and D switches it for each camera. The cockpit keeps its own dashboard setting. Replays keep the original cameras. Both players can use the chase cameras in split screen.

### Shadows

Shadows casts hard shadows from a fixed sun onto the track, the cars, and the grass. It also casts them on the car menu's turntable. Shadowed parts take the game's own darker colours. Some GPUs store the numbers behind the shadows too coarsely. On those, Shadows switches itself off and leaves the Plugins page. Switch off its Scenery shadows setting to keep only the shadows of the cars and crash pieces. The scenery then keeps the game's own colours.

### Baked shadows

The handheld build has Baked shadows for GPUs that can't run Shadows. It casts the same shadows. The first race on a track takes a few seconds longer while it works out that track's shadows. It keeps them for the next race. It has the same Scenery shadows setting. With that setting off, the first race on a track takes no longer. It is off until you switch it on.

### Respawn

Respawn puts you back on the road when you are lost. The respawn key moves your car back to the last road tile you reached and stops it there. Before a jump, a loop, or a corkscrew, your car goes 3 tiles further back, so it has room to speed up.

Three seconds after a crash, your car goes back on the road, 3 road pieces back. The computer opponent's car does too. Respawn works for both players in split screen.

### Plugin keys

The **Controller** column names buttons as on a PlayStation controller, as [Controls](#controls) explains. Player 2 uses their own controller.

| Plugin | Action | Player 1 | Player 2 | Controller |
|---|---|---|---|---|
| Boost | Boost | Shift | M | Cross |
| Respawn | Respawn | Tab | H | Triangle |
| Jukebox | Next and previous radio song | N and B | | Right stick right and left |
| Split screen | Drive | | I, J, K, and L | R2, L2, and left stick |
| Split screen | Shift up and down | | U and O | R1 and L1 |
| Split screen | Next camera | | P | Circle |
| Split screen | Dashboard | | ; | Share or Create |
| Split screen | Follow the other car | | ' | R3 |

</details>

## Run

Download the file for your system from the [releases page](https://github.com/llamallama/Modern-Stunts/releases):

| System | File | To run it |
|---|---|---|
| Linux | `stunts-appimage.tar.gz` | Extract it and open `Modern-Stunts-x86_64.AppImage` in the `Modern Stunts` folder. |
| Linux | `stunts-linux.tar.gz` | Extract it and run `modern-stunts` in the `Modern Stunts` folder. |
| macOS | `stunts-macos.zip` | Unzip it and open `Modern Stunts.app` in the `Modern Stunts` folder. |
| Windows | `stunts-windows.zip` | Extract it and run `modern-stunts.exe` in the `Modern Stunts` folder. |
| ARM handheld | `stunts-portmaster.zip` | Extract it. Put `modernstunts` in the handheld's `ports` folder. Put `Modern Stunts.sh` in the folder that the Ports menu lists, which is `ROMS/Ports` on muOS. Start it from Ports. It needs PortMaster, and it is tested only on muOS. |

To build the game yourself, follow [docs/development.md](docs/development.md).

### What you need

Modern Stunts ships none of the original's files. It links to no downloads of them either.

| You need | Where it comes from |
|---|---|
| The Stunts files | Your own copy of Stunts 1.1, from its original disks. The sound drivers `AD15.DRV` and `MT15.DRV` must be the 1.1 versions. With another `AD15.DRV`, the game has no sound. With another `MT15.DRV`, it plays the AdLib in place of the MT-32. |
| MT-32 ROMs, only for MT-32 sound | A control ROM and a PCM ROM, as `.rom` or `.bin` files, read from your own Roland MT-32 or CM-32L. AdLib sound needs no ROMs. |

The MT-32 ROMs can be whole files or one file per chip. The game reads every `.rom` and `.bin` file in `roms/`. An MT-32 with firmware 1.0.7, read chip by chip, gives these four files:

| File | Size | Contents |
|---|---|---|
| `mt32_1.0.7.ic26.bin` | 32 KB | Control ROM, chip IC26 |
| `mt32_1.0.7.ic27.bin` | 32 KB | Control ROM, chip IC27 |
| `r15179844.ic21.bin` | 256 KB | PCM ROM, chip IC21 |
| `r15179845.ic22.bin` | 256 KB | PCM ROM, chip IC22 |

### Game files

Put the original's files in `stunts/` beside the game, and launch it. To use another folder, name it:

```sh
./build/linux/modern-stunts -- --data-dir=/path/to/stunts
```

The `STUNTS_DIR` environment variable can replace `--data-dir`. An AppImage looks for its folders beside the `.AppImage` file, and a macOS app beside the `.app`. [docs/flags.md](docs/flags.md) lists every flag.

### Native library

Keep the native library beside the executable. It is the `.so` file on Linux and the `.dll` file on Windows. On macOS it is inside the `.app`. Without it, the game has no AdLib or MT-32 sound and runs slower.

### macOS

Unzip `stunts-macos.zip` to get the `Modern Stunts` folder with the app. It needs macOS 26 or later. Apple has notarized the app, so macOS opens it without a warning.

### MT-32

The game uses the MT-32 when it finds the ROMs. You can also choose it in the **Options** menu, or add `--sound=mt`. Munt needs the ROMs in a `roms/` folder beside the game, next to `stunts/`.

<details>
<summary>User folder and plugin folder</summary>

### User folder

The game keeps its settings, logs, and plugin data in a user folder:

| System | User folder |
|---|---|
| Linux | `~/.local/share/Modern Stunts/` |
| macOS | `~/Library/Application Support/Modern Stunts/` |
| Windows | `%APPDATA%\Modern Stunts\` |

### Plugin folder

Plugins go in `plugins/` beside the game, next to `stunts/`. A plugin from that folder starts switched off.

A plugin is a program with the same access to your files as the game. Install only plugins you trust. The **Plugins** page lists a damaged plugin or archive with the reason, and the game does not load it.

</details>

<details>
<summary>Controls</summary>

### Controls

The controls are the original's. You can change them on the **Controls** pages.

The tables on this page name controller buttons as on a PlayStation controller. Other controllers use the button in the same place. The **Controls** pages show each button's own name.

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

</details>

## Writing plugins and working on the game

[docs/development.md](docs/development.md) covers building, debugging, and the regression checks. To write your own plugin, start from the guide in `docs/plugins/` and the small example plugins in `docs/plugin_examples/`. [PROGRESS.md](PROGRESS.md) lists every feature, and [docs/formats.md](docs/formats.md) describes the file formats.

## Credits

The sharper menu backgrounds, opponent portraits, and horizons come from [Chocolate Stunts](https://commonloon102.github.io/restunts-bb11/) by CommonLoon102. So does the method that draws the horizon at any tilt. Its pictures are in `game/assets/updated_graphics/`.

The menu songs are the [PlayStunts](https://playstunts.com/) project's Suno arrangements of the original game's music, and PlayStunts gives no license for them.

[THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt) holds the licenses of the engine, libraries and music the game includes, and it names each track and its source. Release builds ship it beside the game.
