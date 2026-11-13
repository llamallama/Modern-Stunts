# Validation checklist: original vs this version

Everything to compare by hand. Tags: **(not built)** means this version does not have it yet, so there is nothing to compare; **(approx)** means it exists but is known not to follow the original exactly.

Element ids are the track file bytes in hex. Rotations are as stored in the original table.

Test tracks: `tracks/corkscrew.trk` (one corkscrew on a plain road, just ahead of the free camera's start), `tracks/all_items_1..3.trk`, `tracks/terrain_all.trk`, `tracks/surfaces.trk`, `tracks/bridge.trk`, `tracks/ramp_s.trk`. The game runs at full monitor resolution, with no pixelated look and no graphics detail settings, so those are not compared. Everything is compared against the original at its highest detail setting. Useful flags: `--track=`, `--place=col,row,heading`, `--car=`, `--chase=back,up,right`, `--free`. The all_items tracks were not built to pass the original's track check, so confirm the original will load them.

## Test tracks, in order

Copy `tracks/validation/*.TRK` into the original game's folder. Each one passes the original's own track check (`game/tools/check_tracks.gd`, regenerate with `python3 tools/gen_validation_tracks.py`). Ours: `./build/linux/stunts -- --track=tracks/validation/V01ROAD.TRK`. Together they place every element you can place in the editor; each track runs clockwise, so every rotation appears.

| Track | Scenery | What it shows |
|---|---|---|
| V01ROAD | desert | Road: straights, 4 tight and 4 wide corners |
| V02DIRT | tropical | The same in dirt |
| V03ICE | alpine | The same in ice |
| V04RAMPS | city | Ramps, solid ramps and bridges, up and down, both axes |
| V05ELEV | country | Elevated straights, all elevated corners, elevated spans over road |
| V06SPIRL | tropical | Large spirals, left and right, up and down |
| V07BANK | tropical | Banked straights, banked corners, every way on and off a bank |
| V08PIPE | tropical | Pipes, pipe entrances, half pipes |
| V09HIWAY | tropical | Highway and its entrances (animated lights) |
| V10SPEC | tropical | Tunnels, loops, corkscrews, slalom, chicanes |
| V11JUNC | tropical | T junctions, all three surfaces |
| V12FORK | tropical | Crossroads (all surfaces) and forks |
| V13HILL | tropical | Plus-shaped hill: every slope, outer and inner corner; road over it both ways |
| V14HILL2 | tropical | Ramps off the hill heading north and west, onto elevated road |
| V15HILL3 | tropical | Ramps off the hill heading south and east |
| V16HILL4 | tropical | Dirt road over the hill |
| V17HILL5 | tropical | Ice road over the hill |
| V18LAKE | tropical | Lake and the four coast pieces |
| V19SCENE | tropical | Every building, tree and plant in all rotations, on a grid inside the circuit |

## 1. Whole picture

- [ ] Field of view and horizontal stretch at the same camera position
- [ ] Palette: every color against the original
- [ ] Sky color and ground color on each scenery
- [ ] Horizon backdrop, DESERT (built from skybox_op; not compared with the real game)
- [ ] Horizon backdrop, TROPICAL (built from skybox_op; not compared with the real game; no tropical .PVS exists)
- [ ] Horizon backdrop, ALPINE (built from skybox_op; not compared with the real game)
- [ ] Horizon backdrop, CITY (built from skybox_op; not compared with the real game)
- [ ] Horizon backdrop, COUNTRY (built from skybox_op; not compared with the real game)
- [ ] Backdrop scrolls correctly when turning and pitching (built; roll != 0 never looked at; not compared)
- [ ] Draw distance: the original source draws 23 tiles, ours the whole map **(approx)**. Your screenshots show more than 4 tiles, so establish what the game really does
- [ ] Polygon sort order: what hides what, in every overlap (original has no depth buffer) **(approx)**
- [ ] Coplanar surfaces: road markings, kerbs, windows drawn in the right order **(cars: plain depth test like Chocolate Stunts, attached decals by its family rule in two parts, see PROGRESS_ARCHIVE.md 2026-11-11 "Visibility made plain depth"; checked by eye on the Tesla and the McMurtry, the stock cars and two fixed track views. Track shapes: `TrackMesh`, c5be5e4's layer bias/push path, see PROGRESS_ARCHIVE.md 2026-11-12; only the corkscrew checked so far)**
- [ ] Dithered materials: drawn as a full resolution pixel hatch as Chocolate Stunts does (the original uses 320x200 pixels) **(built; FETR grille and COUN tail lights compared by eye with Chocolate frames, bridges and fences not compared)**
- [ ] Line width near and far **(approx)**, measured from your screenshots
- [ ] Lines hidden or shown by view angle (per-primitive view masks)
- [ ] Sphere primitives: camera-facing disc of radius |v0 - v1| **(built; only FW12 car1 has one; not compared)**
- [ ] Back faces: culled by projected winding unless flag 1, as Chocolate does for nearby shapes; the view-sector masks for far objects are not ported **(built, car bodies checked by eye)**
- [ ] Car lines at their own depth, not the shape origin's (hood and pillar lines no longer show through the body) **(built; TERR compared with a Chocolate frame by eye)**
- [ ] Car shadow: plan-view silhouette at 96/255 on the contact plane, shifted along the sun (Chocolate Stunts addition, not in the original) **(built; looks fainter and smaller than Chocolate's in a side-by-side the user judged; follows the car on hills and in the air; steered wheels not in the mask)**
- [ ] Single-pixel primitives **(not built)**

## 2. Track elements you can place

- [ ] `road` (v28 paints3 p4:7). Span 0. Elements: paint 0: 00 0°, 04 0°, 05 90°; paint 1: 0E 0°, 0F 90°; paint 2: 18 0°, 19 90°
- [ ] `fini` (v30 paints3 p4:13). Span 0. Elements: paint 0: 01 0°, B3 180°, B4 90°, B5 270°; paint 1: 86 0°, 87 180°, 88 90°, 89 270°; paint 2: 93 0°, 94 180°, 95 90°, 96 270°
- [ ] `turn` (v34 paints3 p4:9). Span 0. Elements: paint 0: 06 270°, 07 0°, 08 180°, 09 90°; paint 1: 10 270°, 11 0°, 12 180°, 13 90°; paint 2: 1A 270°, 1B 0°, 1C 180°, 1D 90°
- [ ] `stur` (v100 paints3 p3:2 p4:32). Span 3. Elements: paint 0: 0A 270°, 0B 0°, 0C 180°, 0D 90°; paint 1: 14 270°, 15 0°, 16 180°, 17 90°; paint 2: 1E 270°, 1F 0°, 20 180°, 21 90°
- [ ] `elrd` (v52 paints1 p4:13). Span 0. Elements: paint 0: 22 0°, 23 270°
- [ ] `ramp` (v40 paints1 p3:2 p4:11). Span 0. Elements: paint 0: 24 90°, 25 270°, 26 0°, 27 180°
- [ ] `rban` (v46 paints1 p3:9 p4:12). Span 0. Elements: paint 0: 28 0°, 29 90°, 2A 180°, 2B 270°
- [ ] `lban` (v46 paints1 p3:9 p4:12). Span 0. Elements: paint 0: 2C 0°, 2D 90°, 2E 180°, 2F 270°
- [ ] `bank` (v42 paints1 p4:13). Span 0. Elements: paint 0: 30 180°, 31 0°, 32 270°, 33 90°
- [ ] `btur` (v134 paints1 p4:54). Span 3. Elements: paint 0: 34 270°, 35 0°, 36 180°, 37 90°
- [ ] `brid` (v44 paints1 line:4 p3:2 p4:11). Span 0. Elements: paint 0: 38 90°, 39 270°, 3A 0°, 3B 180°
- [ ] `chi2` (v112 paints1 p4:36). Span 3. Elements: paint 0: 3C 0°, 3F 90°
- [ ] `chi1` (v112 paints1 p4:36). Span 3. Elements: paint 0: 3D 90°, 3E 0°
- [ ] `loop` (v81 paints1 p4:24). Span 1,2. Elements: paint 0: 40 0°, 41 90°
- [ ] `tunn` (v40 paints1 line:15 p4:11). Span 0. Elements: paint 0: 42 0°, 43 270°
- [ ] `pipe` (v48 paints1 p4:17). Span 0. Elements: paint 0: 44 0°, 45 90°
- [ ] `spip` (v50 paints1 p3:12 p4:9). Span 0. Elements: paint 0: 46 0°, 47 180°, 48 270°, 49 90°
- [ ] `inte` (v64 paints3 p4:19). Span 0. Elements: paint 0: 4A 0°; paint 1: 7D 0°; paint 2: 8A 0°
- [ ] `offl` (v47 paints3 p3:1 p4:15). Span 0. Elements: paint 0: 4B 0°, 4C 270°, 4D 180°, 4E 90°; paint 1: 7E 0°, 7F 270°, 80 180°, 81 90°; paint 2: 8B 0°, 8C 270°, 8D 180°, 8E 90°
- [ ] `offr` (v47 paints3 p3:1 p4:15). Span 0. Elements: paint 0: 4F 0°, 50 270°, 51 180°, 52 90°; paint 1: 82 0°, 83 270°, 84 180°, 85 90°; paint 2: 8F 0°, 90 270°, 91 180°, 92 90°
- [ ] `hpip` (v48 paints1 p4:21). Span 0. Elements: paint 0: 53 0°, 54 90°
- [x] `vcor` (v92 paints1 p4:29) **(looks right to the user, who knows the original by memory, 2026-11-12, free camera on `tracks/corkscrew.trk`; not compared frame by frame)**. Span 1,2. Elements: paint 0: 55 0°, 56 90°
- [ ] `sofl` (v128 paints3 p3:2 p4:37 p5:1). Span 3. Elements: paint 0: 57 0°, 58 270°, 59 180°, 5A 90°
- [ ] `sofr` (v128 paints3 p3:2 p4:37 p5:1). Span 3. Elements: paint 0: 5B 0°, 5C 270°, 5D 180°, 5E 90°
- [ ] `sram` (v38 paints1 p3:2 p4:11). Span 0. Elements: paint 0: 5F 90°, 60 270°, 61 0°, 62 180°
- [ ] `selr` (v36 paints1 p4:13). Span 0. Elements: paint 0: 63 0°, 64 270°
- [ ] `elsp` (v32 paints1 p4:9). Span 0. Elements: paint 0: 65 0°, 66 270°, 67 0°, 68 270°, C2 0°, C3 270°, C4 180°, C5 90°
- [ ] `sest` (v152 paints1 p4:72). Span 3. Elements: paint 0: 69 270°, 6A 0°, 6B 180°, 6C 90°
- [ ] `wroa` (v82 paints1 p3:2 p4:25). Span 0. Elements: paint 0: 6D 0°, 6E 270°
- [ ] `gwro` (v63 paints4 p4:22 p5:1 p8:1). Span 0. Elements: animated: 6F 0°, 70 90°, 71 180°, 72 270°
- [ ] `barr` (v26 paints1 p4:8 p5:4). Span 0. Elements: paint 0: 73 0°, 74 270°
- [ ] `lco0` (v249 paints1 p4:105). Span 3. Elements: paint 0: 75 0°, 76 270°, 77 180°, 78 90°
- [ ] `rco0` (v249 paints1 p4:105). Span 3. Elements: paint 0: 79 0°, 7A 270°, 7B 180°, 7C 90°
- [ ] `palm` (v44 paints1 p3:6 p4:18). Span 0. Elements: paint 0: 97 0°
- [ ] `cact` (v60 paints1 p3:17 p4:39). Span 0. Elements: paint 0: 98 0°
- [ ] `tree` (v22 paints1 p3:2 p4:6). Span 0. Elements: paint 0: 99 0°
- [ ] `tenn` (v22 paints1 line:9 p4:2). Span 0. Elements: paint 0: 9A 0°
- [ ] `gass` (v96 paints1 line:4 p3:1 p4:46 p5:1). Span 0. Elements: paint 0: 9B 0°, 9C 180°, 9D 270°, 9E 90°
- [ ] `barn` (v36 paints1 line:11 p4:6 p7:2). Span 0. Elements: paint 0: 9F 0°, A0 180°, A1 270°, A2 90°
- [ ] `offi` (v44 paints1 p4:14). Span 0. Elements: paint 0: A3 0°, A4 180°, A5 270°, A6 90°
- [ ] `wind` (v110 paints4 p3:32 p4:65). Span 0. Elements: animated: A7 0°, A8 180°, A9 270°, AA 90°
- [ ] `boat` (v87 paints1 line:7 p3:11 p4:26 p8:2). Span 0. Elements: paint 0: AB 0°, AC 180°, AD 270°, AE 90°
- [ ] `rest` (v80 paints4 line:26 p3:2 p4:31). Span 0. Elements: animated: AF 0°, B0 180°, B1 270°, B2 90°

## 3. Elements the game substitutes internally

Not placeable. Hill-road pieces replace roads on slopes, the others are overlays and second parts of multi-tile pieces. Our hill-road mapping is inferred, not the original routine **(approx)**.

- [ ] `rdup` (v54 paints3 p4:19). Span 0. Elements: paint 0: B6 0°, B7 270°, B8 180°, B9 90°; paint 1: BA 0°, BB 270°, BC 180°, BD 90°; paint 2: BE 0°, BF 270°, C0 180°, C1 90°
- [ ] `lco1` (v28 paints1 p4:7). Span 3. Elements: paint 0: C6 0°, C7 270°, C8 180°, C9 90°
- [ ] `rco1` (v28 paints1 p4:7). Span 3. Elements: paint 0: CA 0°, CB 270°, CC 180°, CD 90°
- [ ] `loo1` (v79 paints1 p4:24). Span 1,2. Elements: paint 0: CE 0°, CF 90°
- [ ] `tun2` (v28 paints1 p4:7). Span 0. Elements: paint 0: D0 0°, D1 90°
- [ ] `pip2` (v16 paints1 p4:5). Span 0. Elements: paint 0: D2 0°, D3 90°
- [ ] `sigl` (v31 paints1 p3:1 p4:8 p5:2). Span 0. Elements: paint 0: D4 0°
- [ ] `sigr` (v31 paints1 p3:1 p4:8 p5:2). Span 0. Elements: paint 0: D5 0°
- [ ] `fenc` (v22 paints1 line:8 p4:2). Span 0. Elements: paint 0: D6 0°

## 4. Terrain

- [ ] `lake`, terrain 1: water
- [ ] `lakc`, terrain 2-5: four coast rotations
- [ ] `high`, terrain 6: plateau, element sitting on it
- [ ] `goup`, terrain 7-10: four slopes
- [ ] `gouo`, terrain 11-14: four outer corners
- [ ] `goui`, terrain 15-18: four inner corners
- [ ] Road on each slope direction
- [ ] Elements on plateau tiles, one `high` block per tile covered
- [ ] Elevated corners over terrain
- [ ] Seams between neighbouring terrain tiles
- [ ] Plain ground to map edge

## 5. Other world objects

- [x] Border fence `fenc`/`zfen` along map edges **(built: `TrackScenery._build_fences`, formerly `track_view._build_fences`, seg003.asm fence draw; north/south order fixed 2026-11-11; checked by screenshot and the shape's extents, not driven into)**
- [x] Border fence corner `cfen`/`zcfe` **(built, same routine; corner rotation checked by screenshot only)**
- [ ] Clouds `cld1`, `cld2`, `cld3`: shape, position, drift with turning (built, `Horizon.clouds`; positions random per run unless `--cloud-random=N`; not compared)
- [ ] Warning sign left `sigl` and right `sigr`: placement on every track
- [ ] Sign knocked over when hit: 8 pieces (`exp0`-`exp3`) fan out ahead of the car and tumble until they fall below the car's height
- [ ] Start flag `flag`: the original never draws it (shape 110 is referenced by no code; found by searching asmorig and frame.c); nothing built
- [ ] Debris shapes `exp0`-`exp3` in GAME files (built, not compared)
- [ ] Transporter truck `truk` at the start line before the race: position, paint, ramp lowering, car rolling off its deck (the deck and ramp are drivable planes 0x83/0x84 while the race has not started) (built, not compared: measured only by headless trace and screenshots; box side colour at paint 0 unverified)
- [ ] `hig1`, `hig2`, `hig3`, `temp`: find where the original shows them **(not built)**

## 6. Cars

For each car check: body against the original, all 7 paint jobs, wheels (tread, ring, hub), body lines, debris pieces. Ours uses `car1` only and paint 0. The extra cars from Chocolate Stunts (TERR the Tesla Roadster Rocket, MCMU) load from `cars/`; TERR's chase view was judged by the user to look much better after the line, decal and glass fixes (2026-11-11), the other cars were compared against Chocolate frames by eye only.

- [ ] ANSX
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] AUDI
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] COUN
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] FGTO
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] JAGU: `car1` has only 2 wheel primitives
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] LANC
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] LM02: 5 wheels, spare included; has lines
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] P962
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] PC04
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] PMIN: axle lines use wheel vertices; `car0` has a sphere
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)
- [ ] VETT
  - [ ] `car1` chase shape
  - [ ] paint jobs 1-7 **(not built)**, ours is paint 1 only
  - [ ] `car0` model on the car selection screen **(not built)**
  - [ ] `exp0`-`exp3` debris (built from the car file, not compared)

## 7. Animations

- [x] Windmill blades (accepted by the user)
- [x] Highway entrance lights (accepted by the user)
- [x] Joe's neon, blink timing (accepted by the user)
- [x] Front wheels steer (compared with the original by the user)
- [ ] Wheels follow suspension
- [ ] Brake lights (built, not compared: off 0x2E, on 0x2F)
- [x] Crash explosion sprites (accepted by the user after watching it; built; compared by measurement against one frame of the user's footage only: size ratio and centre close, not frame exact; camera is a stand-in, so size can differ until the original camera is ported): ex01-ex03 cycle every 4 frames, size, position, clipping to the car's rectangle
- [x] Flying debris (accepted by the user after watching it; built; compared by eye against the user's footage: ring of pieces from the car, speed, height, how long they fly, colours; not measured): sign pieces and the car's own pieces; hidden in the cockpit view as in the original
- [ ] Start flag: the original has no code that draws it; nothing built
- [ ] Truck ramp lowering at the start (built, not compared: 8 angle units per tick to 0x1C2, car drives off at stage 2, sequence ends at tick 149 on DEFAULT.TRK; Space/Enter skip it; the race starts on the first arrow key press)
- [x] Windscreen crack (accepted by the user; built; the user's footage of the full crack: 2289 of our 2315 white pixels are white at the same place in the video frame, 98.9%, the video's extra white pixels are clouds and the timer; stage timing looks the same by eye, not measured): stage timing (4 stages), line positions, black outline, picture size and position without the dashboard; needs the real view height once the dashboard exists
- [x] Sinking screen in water (accepted by the user; built; measured against the user's footage: rise rate 50 rows/s = full in 4 s, start at the crash, colour (0,127,210) vs ours (0,129,210), all match): water colour, how fast it rises (full after 4 seconds), that it covers the whole view
- [x] Steering wheel in cockpit (accepted by the user after playing every car; built: whl1-3 by `|steering| >> 3`, the mark on the rim; not compared numerically with real-game frames)
- [x] Gauges (accepted by the user after playing every car; built: speed and rev needles or digits, gear box and knob; not compared numerically with real-game frames)
- [x] Car disappears in one frame when it lands in water (compared with the original by the user)

## 8. Cameras and display

- [ ] F1 cockpit view (camera mode 0): eye at `car_height - 6`, turns with the car (dashboard built; the eye starts from the body, `car_posWorld1.ly >> 6`, and the waiting car's body is 8 units above its wheels as `init_carstate_from_simd` sets it; at the start line the road marks, pillars and text matched a Chocolate Stunts frame by eye, not measured after the last fix)
- [ ] Dashboard art per car (`STDA*`, `STDB*`) and D toggling it **(art built and accepted by the user for every car; the D toggle is built (`DriveCamera.key`), not compared)**
- [ ] F2 trackside camera (mode 1, `game_vec1` follows the car: 0x10E above it, towards it when more than 0x1C2 away) **(built, aims at the guide point like the original; camera position at the start matched a real-game frame within the 20 unit solve; not compared while driving)**
- [ ] F3 camera (mode 2): 210 away, azimuth 464, elevation 80 from the car, aimed at 0x32 above it **(built; matches the original camera code run in the VM on a 770 tick drive; arrows and +/- only exist on the replay screen, not built)**
- [ ] F4 camera (mode 3): the track camera nearest the car (`trackdata9`, re-picked twice a second) **(built; matches the original camera code run in the VM on a 770 tick drive)**
- [ ] C cycles the four cameras, not before the start; F1-F4 pick one; D toggles the dashboard (shown in every mode); crack and sinking only in mode 0; mode and dashboard reset at a race start **(built, from the asm; not compared with the real game)**
- [ ] T follows the opponent's car instead of yours **(not built)**
- [ ] R shows and hides the replay bar **(not built)**
- [ ] H toggles HKeyFlag (find what it does); ours uses H to hide the help text **(not built)**
- [ ] M shows the mouse message **(not built)**
- [ ] Esc ends the race **(not built)**
- [ ] Any other key starts the race from the start line **(not built)**
- [ ] Replay controls: play, pause, rewind, fast forward, camera choice **(not built)**
- [ ] Race timer (built: FONTLED "mm:ss" at (0x8C, roofbmpheight + 2) with a colour 0 shadow, from game_frame; only the rate was compared: 6 s per 6 s in both games over 48 s; digits and position not compared pixel by pixel; pause state not built; after the finish it keeps counting for one second as the original does, then shows the final time with the penalty and stays: DEVIATION, user's decision until the evaluation screen exists, where the original leaves the race)
- [ ] "Fasten your Seatbelt!" while waiting at the start line (built: GAME.PRE `epre`, FONTDEF, centred at y 0x5A; lined up with a Chocolate Stunts frame by eye) Compared with the user's DOSBox video of the original (2026-11-13, Indy car, DEFAULT.TRK), sampled to 320x200: same pixels, 0 differing.
- [ ] Penalty display (built from draw_ingame_text, seg003.asm: GAME.PRE `epen` + the penalty time, FONTDEF, centred at y 0x66, while show_penalty_counter runs (4 s), camera mode 0 and not crashed only; seen in our render after a shortcut, not compared with the original) Compared with the user's DOSBox video of the original (2026-11-13, Indy car, DEFAULT.TRK), sampled to 320x200: "Penalty Time = 0:" same pixels, 0 differing (the digits were not compared: different shortcuts).
- [ ] Speedometer, tachometer **(not built)**
- [ ] Messages during the race (built from draw_ingame_text, camera mode 0 and not crashed only: turn arrows (SDGAME2 left/righ at (0x94, 0x5D)) and "Wrong Way" (GAME.PRE `ewww`, centred at y 0x5D); the state behind them (TrackGuide, field_45D) matches the original's player_op run in the VM tick by tick (DEFAULT.TRK, V01ROAD, V11JUNC and V12FORK, 0 differences); seen in our renders, not compared with the original's picture. Not built: "Opponent Near" and its arrows (no opponents), the copy protection text (taken as passed)) Compared with the user's DOSBox video of the original (2026-11-13, Indy car, DEFAULT.TRK), sampled to 320x200: left arrow, right arrow and Wrong Way same pixels, 0 differing. Opponent Near not built.

## 9. Driving, each car

- [ ] 0-60 and top speed
- [ ] Gear shifts: automatic and manual **(manual not built)**
- [ ] Braking distance
- [ ] Steering rate at low and high speed
- [ ] Grip on road, dirt, ice, grass
- [ ] Slide and spin start speeds
- [ ] Recovery from a spin
- [x] Suspension bounce over bumps and landings **(matches the original's `update_player_state` tick for tick, 2026-11-12, see "Collisions against the original's code" below; the user's own drive is still open)**
- [x] Jump height, distance and landing attitude **(the wheel, plane and landing code matches the original's routine tick for tick, 2026-11-12; speed going into a jump comes from the engine code, not compared)**
- [x] Wall contact at low and high speed **(matches the original's `update_player_state` tick for tick, 2026-11-12, see "Collisions against the original's code" below; the user's own drive is still open)**
- [x] Hitting buildings on grass **(matches the original's `update_player_state` tick for tick, 2026-11-12, see "Collisions against the original's code" below; the user's own drive is still open)** **(the wall-push guard that was not in the original is removed)**
- [x] Hitting trees, poles, gate posts, signs **(matches the original's `update_player_state` tick for tick, 2026-11-12, see "Collisions against the original's code" below; the user's own drive is still open)**
- [x] Each crash type and when it triggers **(when each crash is called matches the original's routine tick for tick, 2026-11-12; what happens on screen after it is not part of that check)**
- [x] Water: all wheels in, partly in **(matches the original's `update_player_state` tick for tick, 2026-11-12, see "Collisions against the original's code" below; the user's own drive is still open)**
- [x] Map edge **(matches the original's `update_player_state` tick for tick, 2026-11-12, see "Collisions against the original's code" below; the user's own drive is still open)**
- [ ] Reversing
- [ ] Restart after a crash

## 10. Driving every element, both directions

- [ ] Straights: road, dirt, ice
- [ ] Tight corners: road, dirt, ice
- [ ] Wide 4-tile corners: road, dirt, ice
- [ ] Elevated road, spans and pillars: on top and underneath
- [ ] Ramps: up, off the top, into the side, underneath
- [ ] Solid ramps
- [ ] Banked corners: left and right, each entry
- [ ] Bank straights and transitions
- [ ] Bridges
- [ ] Chicanes
- [ ] Loops: without steering and with **(never compared)**
- [ ] Corkscrews, up and down **(the look is judged right by the user from memory, 2026-11-12; the car's tick on them matches the original's routine at 30, 60 and 110 mph from four directions; a full drive through one by the user is still open)**
- [ ] Tunnels
- [ ] Pipes and pipe entrances **(never compared)**
- [ ] Half pipe **(never compared)**
- [ ] Highway, median, entrances and exits
- [ ] Forks left and right, each branch
- [ ] Slalom road
- [ ] Crossroads
- [ ] Elevated corners
- [ ] Start and finish in each rotation, gate posts
- [ ] Hill roads, each direction, crest jumps
- [ ] Lake and coast edges

## 11. Race rules and game flow

- [ ] Track check refuses a bad track, ours still runs it **(approx)**
- [ ] Start countdown **(not built)**
- [ ] Lap and finish detection (built: start line crossings and update_crash_state(3) in TrackGuide, checked against the original's player_op in the VM, finishes included; game_total_finish = game_frame + penalty; the race end count (byte_449DA) after one second; no evaluation screen) The user's video: the timer counts to 2:10 after the line, then the evaluation screen shows 2:39.85 = 2:09.85 + 0:30 penalty, our total_finish rule.
- [ ] Missed-piece and shortcut penalties (built: detect_penalty run in the VM, penalty_time = skipped pieces * 3 s, checked against the original's player_op tick by tick; not compared with a real-game run)
- [ ] Opponents 1-6: driving **(not built)**
- [ ] Opponent collisions **(not built)**
- [ ] Win and lose screens per opponent **(not built)**
- [ ] High scores **(not built)**
- [ ] Saving and loading replays **(not built)**
- [ ] `DEFAULT.RPL` plays back identically **(not built)**

## 12. Screens

Routine names from the original's code in brackets.

- [ ] Intro and attract mode, playing demo replays with a different camera each time (`run_intro`, `run_intro_looped`) **(not built)**
- [ ] Title **(not built)**
- [ ] Main menu (`run_menu`) **(not built)**
- [ ] Car selection: rotating `car0` model, specs, paint, automatic or manual gears (`run_car_menu`) **(not built)**
- [ ] Opponent selection: the six opponents, their cars and paint (`run_opponent_menu`) **(not built)**
- [ ] Track selection with the track preview, load a track (`run_tracks_menu`, `draw_track_preview`, `do_fileselect_dialog`) **(not built)**
- [ ] Track editor (`TEDIT.PRE`, `SDTEDIT.PES`) **(not built)**
- [ ] Options (`run_option_menu`): every entry; the graphics level menu is left out by design **(not built)**
- [ ] Sound and music on/off messages (`do_sonsof_restext`, `do_mof_restext`) **(not built)**
- [ ] Keyboard, joystick and mouse messages (`do_key_restext`, `do_joy_restext`, `do_mou_restext`) **(not built)**
- [ ] Pause (`do_pau_restext`) **(not built)**
- [ ] End of race: evaluation, high score entry and table (`enter_hiscore`, `end_hiscore`) **(not built)**
- [ ] Replay save and load dialogs (`do_savefile_dialog`, `do_fileselect_dialog`) **(not built)**
- [ ] Quit to DOS question and error messages (`do_dos_restext`, `do_mer_restext`) **(not built)**
- [ ] Credits (`CRED.RES`, `SDCRED.PES`) **(not built)**
- [ ] Fonts: `FONTDEF`, `FONTLED`, `FONTN` **(not built)**

## 13. Sound

- [ ] Engine pitch against revs **(not built)**
- [ ] Skids **(not built)**
- [ ] Crash and landing sounds **(not built)**
- [ ] Menu and race music **(not built)**
- [ ] MT-32 output (user-supplied ROMs) **(not built)**
- [ ] PC speaker, Tandy, AdLib options **(not built)**

- [x] H3D car meshes (Chocolate Stunts' `ST<id>.H3D`, car1 only; MCMU): validated by the user with the other cars (2026-11-11); car0 and car2 not used
- [x] All cars at eight angles against Chocolate Stunts (`tools/inspection.sh`, 2026-11-11): the original game's 16, TERR, MCMU and the 149 imported zakstunts cars; the user validated them all ("All cars work. Validated."), compared by eye with Chocolate frames for the cars he sent pairs for, McMurtry rear included. Still open: the car shadow strength and the Tesla's headlight size against matching Chocolate frames
- [ ] Car ground offset (Chocolate's `shape3d_car_ground.c`): every car drawn with its lowest point on the tire contact plane, then lowered by the surface bias **(built 2026-11-11; FLAG and COUN checked by eye only; the all-cars validation above predates it and needs "inspection time" again)**

- Corkscrew regression (2026-11-12, fixed by the renderer split): `tracks/corkscrew.trk`, free-fly around the `vcor`; the wall stays solid red, nothing red on the road, the same at every camera height. After the split also look at road markings, the gas station, loops and the other track shapes (they should look as in c5be5e4) and run inspection time (cars unchanged).

## Collisions against the original's code (side-by-side test, 2026-11-12)

`game/tools/test_physics_diff.gd` runs the original's `update_player_state` beside ours and compares every tick. Every rotation of every kind was driven into from four directions, on seven lanes plus one lane aimed at each of its solid points. Results: 60 mph on the final code, all 212 elements, 632,223 ticks compared, 4,130 crash ticks on the same ticks on both sides, 0 differences; 110 mph, 613,964 ticks, 0 differences; 30 mph, 1,216,739 ticks, 4 differing ticks on code before the 16 bit fix, those four elements rerun in full on the final code at 0. Terrain ids 1-18 (54 configurations), the start gate posts, the 8 warning signs, the four map edges, and random drives on DEFAULT.TRK and V01..V19 (40 runs): 0 differences on the final code. Set aside as not defined by the routine (it reads stack words it did not write that tick): the "5 passes" crash tick, and a stopped car whose wheel goes under a plane.

- [x] Roads: `fini` `road` `turn` `stur` `inte` `offl` `offr` `sofl` `sofr` `chi1` `chi2` `wroa` `gwro` `barr` `rdup`
- [x] Raised: `ramp` `sram` `brid` `elrd` `selr` `elsp` `sest`
- [x] Banked: `bank` `rban` `lban` `btur` `lco0` `rco0` `lco1` `rco1`
- [x] Stunts: `loop` `loo1` `tunn` `tun2` `pipe` `pip2` `spip` `hpip` `vcor`
- [x] Scenery: `palm` `cact` `tree` `tenn` `gass` `barn` `offi` `wind` `boat` `rest`
- [x] Other: `sigl` `sigr` `fenc`
- [x] The interpreter and its maths helpers (`game/tools/test_vm.gd`, 155,167 checks)
- [ ] The user's own drive: anything that feels different from the original.
