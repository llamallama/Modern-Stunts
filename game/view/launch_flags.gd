class_name LaunchFlags
extends RefCounted
## Command line flags after `--`: `--name=value` or `--name` (true). Debug flags (Debug.DEBUG_FLAGS)
## are dropped unless Debug.ENABLED.
## Flags: --data-dir=PATH (or env STUNTS_DIR), --track=PATH (default DEFAULT.TRK in the data dir),
## --window=WxH (otherwise maximized), --car=ID, --sound=ad|mt (the original's /s switch: AdLib, the
## default, or MT-32, which needs its ROMs: Sound.mt32_roms). With no flags but --data-dir, --window and
## --sound the game starts at the title; any other flag starts the race directly.
## On the way to the title --sound and --window override user://settings.cfg's card and window
## (GameSettings) for that launch only; without them the saved ones are used.
## --settings=PATH: that settings file instead of user://settings.cfg (read and written).
## --plugins-dir=PATH: plugins from that folder (and the game's own res://plugins/) instead of
## plugins/ beside the executable and user://plugins/.
## A scripted launch (--input-script, --rpl, --rpl-play, Godot's --write-movie or --fixed-fps, or
## --headless) reads and writes no settings file and loads no plugins, so tools/input.sh and
## tools/render_check.sh never depend on the user's: the default settings, in memory only, and no
## plugins, unless --settings=PATH or --plugins-dir=PATH says otherwise. The direct race (any other
## flag) uses neither.
## Debug: --opponent=N (OPPn.PRE/.RES), --opp-car=ID, --free, --labels (hex id and shape name over
## every element, T.. for terrain), --camera=N, --dash=0, --no-intro, --cloud-random=N, --near=N,
## --place=tile_x,tile_row,heading_degrees (0 = north, positive turns left),
## --input=BITS --drive-shots=T1,T2,... --out=DIR (fixed input, pictures at those ticks),
## --crash-at=TICK (--crash-kind=2 for water),
## --cams="tile_x,height,tile_row,yaw,pitch[,roll];..." --out=DIR (cam_NN.png each; height in world
## units, a tile is 10.24, 1-4 near the ground; tile_row is the item file row; pitch -1.5708 looks down),
## --sequence=DIR (16 frames orbiting the default track's hill plus sheet.png),
## --soundboard (the race's sounds and the menus' songs outside the game),
## --rpl=FILE (that replay as Load Replay plays it), --rpl-play (from its start at once),
## --record=FILE (a session's keys per tick), --replay=FILE (plays it back with its flags),
## --input-script=FILE (input_script.gd; driven by tools/input.sh start|send|stop).
## A capture: stunts --write-movie scratch/x.avi --fixed-fps 60 -- --replay=scratch/x.txt
## (3 frames per tick; large, delete it after cutting frames).


## The flags of this launch. With `--replay=FILE` the recording is loaded into `recorder` and the
## flags of its session (car, track, camera ...) that are not given now are taken from it.
static func parse(recorder: DriveRecorder) -> Dictionary:
	var flags := {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var parts := arg.substr(2).split("=", true, 1)
		if Debug.ENABLED or not parts[0] in Debug.DEBUG_FLAGS:
			flags[parts[0]] = parts[1] if parts.size() > 1 else true
	if Debug.ENABLED and flags.has("replay"):
		recorder.load_replay(flags["replay"])
		for name in recorder.replay_flags:
			if not flags.has(name):
				flags[name] = recorder.replay_flags[name]
	return flags
