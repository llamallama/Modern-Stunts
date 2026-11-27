# Stunts Improved

Stunts Improved is a faithful reimplementation in Godot 4.7 of Stunts, the 1990 racing game by Distinctive Software and Broderbund. The physics, opponents, menus, track editor and sound are ported routine by routine from the original's disassembly, so races and replays play out exactly as in DOS. It loads the original's files from a folder you supply and bundles no game data.

## What it adds

- **Full resolution.** The game draws at the window's resolution with no pixelation and no detail levels. Cars follow Chocolate Stunts' drawing rules.
- **Sharper pictures.** Menu backgrounds, opponent portraits and horizons are Chocolate Stunts' AI-upscaled versions. The horizon stays in view at any tilt.
- **Live sound card switch.** You can swap AdLib and MT-32 in the Options menu while the game runs. AdLib is an emulated YM3812, and MT-32 is Munt with your own ROMs.
- **Game controllers.** PS4, PS5, Xbox, Switch Pro, Switch 2 Pro, Joy-Con, Steam Deck, Stadia, Luna and NVIDIA Shield controllers work without setup, and others work as a plain controller. They rumble at walls, hard landings, skids and crashes. Switch and Joy-Con rumble is adjusted to feel closer to a PS4 controller. A PlayStation controller's light shows your car's colour in races and on the car menu.
- **Rebindable controls.** Every action, plugin actions included, can take new keys and controller buttons. Options has a Controls page for each player that shows both side by side.
- **Full screen toggle.** F11 or the Graphics page under Options switches between full screen and a window. F11 can be rebound.
- **FPS counter.** The Graphics page can show the frames per second in the top left corner, in races and in the menus.
- **Saved settings.** Music, sound, sound card, window mode, the FPS counter and bindings stay as you left them. The game saves them in `user://settings.cfg`.
- **No 32-car limit.** Custom cars in 3SH or H3D format from `cars/` appear in the car menu after the original's.
- **Plugins.** A plugin can add menus, views, cameras, sounds, cars, physics hooks and track pieces. You switch each plugin on or off on the Plugins page under Options while the game runs. A track that uses plugins gets a `.TRX` file beside it, and a replay gets an `.RPX` file, so the original can still open both. A replay made with other plugins asks to switch them and play. The game ships with eleven plugins, and only Wide dashboard is on by default:
  - **Wide dashboard** fills the window's sides beside the cockpit. You switch it in the in-race Display Options.
  - **Minimap** draws a small map of the track in a corner of the race: your car and the opponent. After a spin, a crash or a wrong turn, it flashes the next stretch of road to reach. Its settings pick the corner, the size, whether the map turns with the car and whether it shows that stretch at all. It stays hidden in replays.
  - **Boost** fills a meter every time you do a stunt, and a respawn takes back what you earned after the place it returns you to. Shift or Cross spends the meter, and the view shakes and blurs while the controller rumbles.
  - **Analog controls** makes the wheel follow the stick, and lets the triggers press the accelerator and the brake part of the way. Its settings have one switch for the steering and one for the pedals.
  - **Split screen** lets you race a friend side by side, on I J K L or a second controller. Pick Player 2 on the opponent menu. Each player can switch each kind of rumble on or off on the Controls page.
  - **Quiet intro** silences the stuck high note in the title song on the MT-32.
  - **Jukebox** plays your own MP3 and Ogg files. A file in `menus/` named `title`, `menu`, `victory` or `gameover` replaces that song. The files in `radio/` play in races, in name order or shuffled, and N and B or the right stick change the track. Its settings have one volume for the menu songs and one for the radio. Both folders are in `plugin_data/jukebox/` in the game's user folder: `~/.local/share/Stunts Improved/` on Linux, `%APPDATA%\Stunts Improved\` on Windows and `~/Library/Application Support/Stunts Improved/` on macOS.
  - **Path indicator** marks the next road tile you need to reach after a spin, a crash or a wrong turn. The tile glows under a small arrow until you get there. Its settings can turn the arrow off and keep a faint glow on that tile all the time. It stays hidden in replays.
  - **Chase cameras** gives you two cameras that trail behind the car while you drive: near and medium. They take the place of the tracking and chase cameras. They swing out in turns and drop back as you speed up. C goes through them, F2 picks near and F3 picks medium. They start without the dashboard, as does the TV camera, and D switches it for each camera. The cockpit keeps its own dashboard setting. Replays keep the original cameras. Both players can use them in split screen.
  - **Shadows** casts hard shadows from a fixed sun onto the track, the cars and the grass, and onto the car menu's turntable. Shadowed parts take the game's own darker colours.
  - **Respawn** puts you back on the road when you are lost. Tab or Triangle moves your car back to the last road tile you reached and stops it there. Before a jump, loop or corkscrew, your car goes 3 tiles further back, so it has room to speed up. Player 2 uses H or their own Triangle. Your car goes back on the road 3 seconds after a crash. The computer opponent's car does too. Respawn works for both players in split screen.

## Run

You build the game yourself, as `docs/development.md` describes. Put the original's files in `stunts/` beside the executable and launch it, or name their folder:

```sh
./build/linux/stunts -- --data-dir=/path/to/stunts --window=1920x1440
```

On Windows, keep the `.dll` file beside `stunts.exe`. Without it the game has no AdLib or MT-32 sound and runs slower. The `STUNTS_DIR` environment variable can replace `--data-dir`. An AppImage looks for `stunts/` beside the `.AppImage` file. Add `--sound=mt` for the MT-32. Munt needs the ROMs in `roms/`, either in the project root or beside the executable or the `.AppImage` file. Plugins go in `plugins/` beside the executable or in `user://plugins/`. A plugin is a program with the same access to your files as the game, so install only plugins you trust. The Plugins page lists a damaged plugin or archive with the reason, and the game does not load it. `docs/flags.md` lists every flag.

The controls are the original's. The arrow keys drive, and C cycles the camera.

## Writing plugins and working on the game

`docs/development.md` covers building, debugging and the regression checks. To write your own plugin, start from the guide in `docs/plugins/`, the sample in `docs/plugin_sample/` and the examples in `docs/plugin_examples/`. `PROGRESS.md` lists every feature, and `docs/formats.md` describes the file formats.

## Credits

The sharper menu backgrounds, opponent portraits and horizons come from [Chocolate Stunts](https://commonloon102.github.io/restunts-bb11/) by CommonLoon102, and so does the method that draws the horizon at any tilt. Its pictures are in `game/assets/updated_graphics/`.
