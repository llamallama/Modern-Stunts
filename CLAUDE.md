# Stunts Improved

Start by reading `PROGRESS.md` (running log and the exact next step).

Cross-platform desktop reimplementation of Stunts (4D Sports Driving) in Godot 4.4, using the original game's data files. Later goals: split-screen multiplayer, new track obstacles, MT-32 sound (via Munt as a GDExtension, user-supplied ROMs). The restunts license was declared irrelevant by the user, so porting its code directly is fine.

## Rules from the user
- Change nothing outside this project folder without asking first (the one exception so far: the podman image pull).
- Keep the simulation free of scene-tree dependencies and stepped at a fixed rate, so split-screen and new obstacles are cheap later.
- Original game files are loaded at runtime from a user-supplied directory, never bundled in exports.
- This needs to be a fully faithful reproduction for this initial version, so don't deviate from the reference source code.
- Exceptions to faithfulness: the game renders at the monitor's full resolution, with no pixelated look, and has no graphics detail settings. It is compared against the original at its highest detail setting.

## Layout
- `game/` Godot project. `game/sim/` holds parsing and (later) simulation code; `game/track_view.gd` is the 3D viewer.
- `build.sh [Linux|Windows|macOS ...]` exports from podman image `docker.io/barichello/godot-ci:4.4` into `build/`. No local Godot install exists or is needed.
- `reference/restunts/` is a clone of github.com/4d-stunts/restunts. Its `stunts/` folder holds the game data files we load. Source of truth for formats: `src/resfile/`, `src/restunts/c/fileio.c` (decompression), `src/restunts/asm/dseg.asm` (data tables), `docs/`.
- `tools/gen_track_objects.py <dseg.asm>` regenerates `game/sim/track_objects.gd`.
- `game/debug.gd`: `Debug.ENABLED` switches off development-only features for the final version (free camera, debug command line flags). Put any new debug feature behind it.

## Run and test
- Run: `./build/linux/stunts -- --data-dir=PATH` (drive mode; `--free` or `F` for the free camera: arrows fly forward/back and turn (Shift: strafe), A/S roll, W/R tilt up/down, Z/C elevate up/down, mouse looks). The original game folder is always given: `--data-dir=PATH` or env `STUNTS_DIR`, no default (the game quits with a message without it). `reference/` is read-only reference, never a data dir. The headless tools in `game/tools/` read env `STUNTS_DIR` (pass it with `podman run -e STUNTS_DIR=/data -v PATH:/data:Z`).
- Command line flags go after `--` as `--name=value`: `--track=PATH` (default `DEFAULT.TRK` in the data dir), `--labels` (hex id and shape name floating over every element, `T..` labels for terrain), `--sequence=DIR` (16 frames orbiting the default track's hill plus `sheet.png`), `--cams="tile_x,height,tile_row,yaw,pitch[,roll];..." --out=DIR` (debug `--near=N` sets the camera near plane, the cockpit uses 0.02) (one `cam_NN.png` per camera; tile_row is the item file row; pitch -1.5708 looks straight down). The window starts maximized.
- Test tracks: `python3 tools/gen_test_tracks.py` writes `tracks/all_items_1..3.trk` (every element id, one per 3x3-tile cell, reading order from the north-west) and `tracks/terrain_all.trk` (terrain ids 1-18 in cells). View with `--track=tracks/all_items_1.trk --labels`. `tracks/surfaces.trk` is a straight road north from the start line that changes surface every few tiles (road, dirt, ice, road, dirt, ice, road); drive it with `./build/linux/stunts -- --track=tracks/surfaces.trk`.
- Validation tracks: `python3 tools/gen_validation_tracks.py` writes `tracks/validation/V01ROAD.TRK` ... `V19SCENE.TRK` (order and contents in `VALIDATION.md`); `game/tools/check_tracks.gd` runs the original's track_setup on them (all must print ok).
- Look at the output after any placement or shape change; I only learn what is wrong by reading screenshots.
- `game/tools/probe.gd` is a scratch headless script (currently dumps shape primitives); `game/tools/item_descriptions.json` holds the wiki's description per element id, extracted from `reference/restunts/docs/format.html`.
- Headless scripts: `podman run --rm -v "$PWD":/work:Z -w /work/game docker.io/barichello/godot-ci:4.4 godot --headless --script res://path.gd`.

## Format findings (verified)
- Packed files (`.P3S`, `.PVS`, `.PRE`): first byte bit 7 set means multi-pass (low bits = pass count, 4-byte header, then passes); each pass starts with type 1 (RLE) or 2 (variable-length codes) plus a 3-byte size. `Pack.unpack` in `game/sim/pack.gd`. Some `.RES` files are not packed; `ResFile.load_file` falls back to raw.
- Resource archive: u32 size, u16 count, count 4-char ids, count u32 offsets, data after `6 + count*8`.
- Shape chunk: 4-byte header (verts, prims, paints, reserved), s16 vertices, two culling tables of 4 bytes per primitive, then primitives (type, flags, per-paint material bytes, vertex indices). Material = index into the VGA palette.
- Palette: chunk `!pal` in `SDMAIN.PVS`, 16 header bytes then 256 x 6-bit RGB (the game loads exactly this for play).
- Z-fighting: `game/sim/coplanar.gd` layers coplanar overlapping polygons per shape and `ShapeMesh` gives them a per-vertex depth bias in a shader (UV.x = layer; no geometry is moved, lifting polygons opened cracks); `tools/probe.gd` lists affected shapes. Do not reintroduce unlifted coplanar geometry (overlays 3 units below their element; there is no 3D ground plane any more, the ground is the horizon backdrop).
- Shape material bytes are NOT palette indices: they go through `material_color_list` (129 words in `dseg.asm`, generated into `game/sim/material_colors.gd`; `ShapeMesh.material_color`). E.g. road paints 19/25/28 -> palette 28/200/112 = dark gray / brown dirt / pale ice. Materials 16 and 17 are the ground and sky colors (palette 108 and 116). `material_pattern_list` marks dithered materials (1) with a 4x4 pixel mask in `material_pattern2_list`; they are drawn alpha-blended by their fill fraction (mask 0 = invisible), see `ShapeMesh`. DEVIATION (user's choice, 2026-11-11): the original paints the mask as a pixel pattern (`draw_patterned_lines`, seg012.asm), we blend; this includes the fences, elevated roads, loops, pipes, ramps, bridges, tennis court and the Audi, Countach, Lancia and LM02 bodies.
- Track `.TRK`: 900 item bytes, 1 skybox byte, 900 terrain bytes. The original's world is left-handed: +X east, +Y up, +Z north (`restunts.c` table setup, `frame.c` `tile_south`). Item file row i is at Z = i * 1024 + 512 and terrain file row j at Z = (29 - j) * 1024 + 512, so the two grids run in opposite directions. Multi-tile items cover the tile to the east and the next lower row (fillers 0xFD/FE/FF point back to the anchor) and are centered on the shared corner. In `track_view.gd` a tile's row is Z >> 10, which is the item file row.
- Overlay indexes at or past the end of `TrackObjects.TABLE` (215) address `TrackObjects.TERRAIN[index - 215]` (the original stores terrain objects right after the element table); e.g. `elsp` elements carry a `goup` slope overlay.
- Item byte indexes `TrackObjects.TABLE` (shape name, rotation where 1024 = full turn, overlay element, paint job, tile span, physical model). One tile is 1024 shape units.
- Godot is right-handed, so everything drawn is converted: position and shape vertices (x, y, -z), element rotation `-TAU * rot / 1024` about Y, car `Y(-heading) X(pitch) Z(-roll)`. The simulation (`game/sim/`) stays in the original's coordinates (`position.z` = Z - 30720). Skipping this conversion mirrors the whole game. Tile (col, row) sits at Godot z = -(row + 0.5) * tile.
- Terrain: byte indexes `TrackObjects.TERRAIN` (0 flat, 1 lake, 2-5 coast, 6 elevated plateau, 7-10 slopes, 11-14 outer corners, 15-18 inner corners). Plateau height is 450 units. Elements on terrain 6 sit at +450 on top of `high` blocks, one per tile covered. A straight road on slope terrain 7-10 is swapped for hill-road element `182 + 4*paint + (terrain-7)` (the view's mapping; the original's `subst_hillroad_track` in seg004.asm also substitutes ramps and runs in `BtoVm`, but the view does not use it yet).

- `state.game_inputmode` (0 before the start, 1 racing, 2 finished) changes `build_track_object`: at 0 the start tile's east half is a raised platform. `TrackMap.create` sets it to 1 (tools); `CarSim.set_input_mode` changes it. The pre-race state is built: start sequence (truck ramp lowers, car drives off, `CarSim.begin_intro`), then waiting at the start line until the first input (see PROGRESS.md). `--place` skips it, debug `--no-intro` waits at the start line. The `flag` shape is never drawn by the original. The VM's other state variables are zero unless set, so check any `state.` read a newly ported routine makes.

- Warning signs: the original's `track_setup` (seg004.asm) walks the path from the start line. A piece whose `si_opp3` is set, reached after more than 3 pieces with `si_opp3` 0, puts a sign on the previous tile (at most 0x30). Position, rotation and type land in `td10_track_check_rel`, `td08_direction_related`, `trackdata23`; `frame.c` draws element `212 + type`. `TrackMap.signs` reads these after running the routine in `BtoVm`.

- Lines (primitive type 2): height / 864 thick and drawn at every distance, measured from the user's real-game screenshots, whose 3D image has 864 lines. The source alone would give one 320x200 pixel and no lines on far tiles (`zres` etc. have none).

- Wheels: `ShapeMesh._add_wheel` follows `preRender_wheel` (tread, ring and hub colors are materials m, m+1, m+2; only the nearer cap is drawn, all at that cap's centre depth). `CarWheelShape` (`sub_204AE`) rewrites car shape vertices 8-31 for steering and suspension. Follow `asmorig/seg004.asm`; the C port of that routine is wrong. `--chase=back,up[,right]` moves the chase camera (negative back shows the car's front).

- The player car is drawn through the depth buffer like every other shape, as Chocolate Stunts' HyperVision renderer does (`track_view._make_car_visuals` / `_update_wheels`: a static `ShapeMesh.build` body, `update_wheels` and `build_lines` rebuilt when the wheels move). The earlier port of the original's painter's order (`ShapeOrder`, `build_ordered`) was removed because it drew some cars wrong (VETT). Sphere primitives are not drawn yet. See PROGRESS.md.

- Crash explosion and car debris: `track_view._update_explosion` / `StuntsSprite.blit` draw SDGAME2 ex01-ex03 over the crashed car exactly as `shape_op_explosion` does, `CarSim.crash` spawns the pieces (see PROGRESS.md); `--crash-at=TICK` (debug, `--crash-kind=2` for water) forces a crash in `--drive-shots`.

- Cockpit: `game/sim/dashboard.gd` composes the dashboard (see PROGRESS.md 2026-11-11); `track_view._apply_view` sets the 3D frustum for the 138-row view. The 2D routines are in `asmorig/seg012.asm`; use `grep -a` there (plain grep skips it).

- Horizon and clouds: `game/sim/horizon.gd` + `track_view._update_sky` (see PROGRESS.md 2026-11-11, "Horizon and clouds"); the class is `Horizon` because `Sky` is a Godot class. Debug flag `--cloud-random=N`. `game/tools/test_sky.gd` checks the camera angle signs.

- Race timer: `game/sim/game_font.gd` (`.FNT` parser, `format_time`) + `track_view._update_timer` (see PROGRESS.md 2026-11-11, "Race timer").

- Recording (debug): `--record=FILE` writes the keys of a play session per game tick (`i TICK VALUE` on change, `e TICK c|r` for the C and Backspace keys, `flag` lines for the session's flags, `end N`) when the window closes and every 200 ticks; `--replay=FILE` plays it back with those flags. A capture the agent can read: `./build/linux/stunts --write-movie scratch/x.avi --fixed-fps 60 -- --replay=scratch/x.txt` (Godot Movie Maker, fixed time per frame, 60 frames per 20 ticks = 3 per tick; the file is large, delete it after cutting frames with ffmpeg).

## Status
Milestones 1 and 2 reached; plain plateau tiles were once drawn at ground level, which showed as dark rectangles shifting through the hill top (fixed) (terrain was first built with mirrored axes and looked broken up close; fixed after a corner-height consistency check): default track renders in 3D (roads, scenery, hills with roads on them) with a free camera and the road network connects. Nothing has been compared side by side with the real game yet.

Not done yet:
- Sky and ground now come from materials 17 and 16 of the color list for every skybox; the scenery files (`DESERT.PVS` etc.) may alter them per skybox, unchecked. No tropical `.PVS` exists.
- Water and coast (terrain 1-5) are drawn but untested: the default track has none. Diagonal-corner terrain (bytes 11-18) renders but is unverified against the original.
- z-bias is replaced by a +5 unit lift on hills; low-detail "z" shapes ignored; dithered materials are blended, not pixel dithered, sphere primitives skipped; no fog or lighting.
- Car shapes and `.RES` car data (`CAR*.RES`, `cinf`/`plan`/`wall` in `GAME.PRE`), physics port from restunts, lap timing, opponents, menus.
- Sound (interface for named sound events first, MT-32 later).
- Not a git repo yet.

## Done: validate every element against the wiki (paused after road/corner script check and user review of all_items tracks)
Goal set by the user: a track containing every element, flown around and checked visually, before moving on to the car. Done so far: test track generator, labels, camera tour flags, overlay fix, description extraction (61 of the ids have text in the wiki; many ids, such as 0x28-0x37, have none). `game/tools/validate_roads.gd` confirms road and corner orientation for the 38 elements whose wiki text names the edges they join. The wiki's "top/bottom" mean south/north (its pictures are in file order); "left/right" mean west/east.
Plan: (1) done: `validate_roads.gd`; (2) a debug tile grid overlay (`--grid`); (3) visual passes over `all_items_1..3` and `terrain_all` for everything else (bridges, ramps, loops, pipes, scenery, elevated pieces); (4) fix, regenerate, rebuild, re-check; record findings above.

## Car physics (ported from restunts' update_player_state; see PROGRESS.md for the history)
Default launch is drive mode: Up accelerate, Down brake, Left/Right steer, Backspace restart, F free camera. `game/sim/car_data.gd`, `car_sim.gd` (engine, steering, grip, crash state), `car_wheels.gd` (4 wheels in 3D: move along the body, wall pushes, planes, gravity, suspension, pose from wheels, top-of-car check), `track_map.gd` (planes from GAME.PRE `plan`, objects, start gate), `bto_vm.gd` + `bto_data.gd` (an interpreter running the original `build_track_object`, `subst_hillroad_track`, `bto_auxiliary1` and `track_setup`, translated from the asm by `tools/gen_bto.py <restunts>/src/restunts/asm`, with the data segment at its real offsets; it gives surface, plane index, ground height, walls for EVERY element, solid objects and signs). Wheel positions are whole numbers in 1/64 world units like the original; matrices are `Y(heading) X(-pitch) Z(-roll)` (mat_multiply is l*r). Test tools in `game/tools/`: `test_car.gd` (surfaces, walls), `test_course.gd` (drive `tracks/*.trk` headless, env TRACK HEADING MAXMPH TICKS FROM TO STEER STEER_FROM), `test_elements.gd` (drives every special element in both directions, prints height/tilt/crash). Test tracks `tracks/bridge.trk`, `ramp_s.trk`, `surfaces.trk` start on a north-facing start line (0xB3).
Known gaps: loops need steering to follow their helix (checked only with the VM and plane data, never against the real game), opponents, lap timing, sound, car-car collisions; the original's 14-bit fixed point maths is floating point here.

- Border fences: `track_view._build_fences` (see PROGRESS.md 2026-11-11, "Border fences").

- Extra cars: drop a car's four files (`CAR<id>.RES`, `ST<id>.P3S` or `.3SH`, `STDA<id>.PVS` or `.VSH`, `STDB<id>.PVS` or `.VSH`) into `cars/` beside the executable or in the project root (git-ignored; holds Chocolate Stunts' MCMU and TERR), or into the game folder; `--car=ID` picks one. `StuntsData.car_dir`/`car_ids`/`custom_car_dirs`; the original cars in the game folder win over a custom one with the same id.

- Camera modes: `game/sim/camera_rig.gd` (`CarSim.camera`) ports the original's four modes (see PROGRESS.md 2026-11-11, "Original camera modes"); `track_view._set_camera_mode/_camera_key/_dash_visible`. C cycles, F1-F4 pick, D toggles the dashboard (shown in every mode). Debug flags `--camera=N`, `--dash=0` replace `--chase`/`--cockpit`, which are gone.

- Track guide: `game/sim/track_guide.gd` is player_op's tail (path piece, next guide point `car_vec_unk3`, penalty, wrong-way state); `detect_penalty` and `sub_18D60` run in `BtoVm` (generated from `asmorig/seg001.asm` by `tools/gen_bto.py`). The trackside camera follows its point. See PROGRESS.md 2026-11-11, "Camera mode 1 corrected".

- Fixed point matrices: `game/sim/mat14.gd` (mat_rot_zxy, mat_multiply, mat_mul_vector as the asm does them) for the camera and `TrackGuide`; the car physics still uses float matrices. `game/tools/test_mat14.gd` checks them (headless tools need `godot --headless --import` once in a fresh container for new class names).

- Camera differential test: `game/tools/test_camera_diff.gd` runs the original `sub_2298C` and the camera part of `update_frame` (translated by `tools/gen_bto.py`, run in `BtoVm`) against `CameraRig` tick by tick; keep it at 0 differences when the camera code changes. Headless tools take `STUNTS_DIR` with a trailing slash (`-e STUNTS_DIR=/data/`).


- Chocolate Stunts reference clone: `scratch/chocolate/repo` (github.com/CommonLoon102/restunts-bb11, git-ignored scratch). The user's comparison frames are Chocolate Stunts (HyperVision) output; the Tesla Roadster Rocket is its extra car TERR (`cars/`). Car render rules taken from it: per-pixel depth for lines, z-bias polygons are decals clipped to their parent (`ShapeMesh._clip_to_parent`), back faces culled by projected winding unless flag 1 (see PROGRESS.md 2026-11-11 "Car lines and decals").

- Car shadow and dither (see PROGRESS.md 2026-11-11 "Car shadow and dither hatch"): `game/sim/car_shadow.gd` (Chocolate's plan-view silhouette shadow, one quad in the car's ground plane) and `ShapeMesh.HATCH_CODE` (dithered materials drawn as a full-resolution pixel hatch, no longer blended). Both follow Chocolate Stunts, not the original game.

- Shape depth rules (see PROGRESS.md 2026-11-11 "Visibility made plain depth"): `ShapeMesh` uses the GPU depth test as is, as Chocolate's doc says its visibility works (no submission order, no ranks). Only attached decals have special rules (`DECAL_SHADER_CODE`, the family rule in two parts) and wheel parts one rank apart. `Coplanar` (game/sim/coplanar.gd) is not used by rendering. Do not add per-car or per-shape tolerances, thresholds or pushes: if a shape looks wrong, find the Chocolate rule it breaks. Car meshes: an `ST<id>.H3D` file in the car's folder replaces the 3SH `car1` (`StuntsShape.parse_h3d`, `StuntsData.load_h3d_shape`).
