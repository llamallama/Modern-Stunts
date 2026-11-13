# Progress log

Append to this as work happens, newest entry last; an entry is at most about 120 words, and past 20 KB entries of finished, merged work move to the archive. Read `CLAUDE.md` first for layout, commands and verified format findings. Older log entries (2026-11-10 to the 2026-11-12 code-quality pass) are in `PROGRESS_ARCHIVE.md`: read it only when a topic needs its history (grep it).

## Current step (update this line every time it changes)
Done 2026-11-13: in-race messages (arrows, Wrong Way, penalty text) and the finish, merged to `main` and matched against the user's video of the original. Branch `validate-messages` (docs only) waits on the user's merge.

## Rules from the user to keep following
- Change nothing outside this folder without asking (the podman image pull was the one exception).
- Do not kill processes I did not start (the user's open game window).
- Screenshots must be looked at, not assumed.
- Do not stop mid-milestone; define the milestone first and say what it is before starting.
- Keep this log and `CLAUDE.md` current.
- Controls must work with arrow keys only (Colemak layout; no WASD).

## Log (recent)

- 2026-11-12 In-race messages and the finish (branch `ingame-messages`; asmorig seg001 `player_op`, `update_crash_state`, `update_gamestate`, seg003 `draw_ingame_text`). `Hud.update_messages`: turn arrows, Wrong Way, penalty text (camera 0, not crashed). `CarSim.crash(3)` / `_count_to_race_end`: final time with penalty, race end one second after the finish. DEVIATION (user's choice until the evaluation screen exists): the timer then shows the final time. game_inputmode stays 1 at the finish (2 is only `init_plantrak`). `test_guide_diff.gd` runs player_op's tail beside `TrackGuide.tail`; fixed BtoVm's stub argument offsets. Checked: guide test 0 differences, test_vm, camera and physics diffs, the four new render shots by eye. Left out: Opponent Near (no opponents), the security text.
- 2026-11-13 field_B6 fixed: `sub_18D60` writes `[output + 12h]`, which is field_B6 when the output is `car_vec_unk3`; it stops the right arrow. `BtoVm.guide_point` now returns it and `TrackGuide` stores it. Guide test 0 differences on DEFAULT.TRK (was 26) and V01ROAD.
- 2026-11-13 In-race messages compared with the user's DOSBox video of the original (Indy, DEFAULT.TRK): seatbelt text, both arrows, Wrong Way and "Penalty Time = 0:" match pixel for pixel at 320x200 (ours rendered at 1600x1200, one original pixel = 5x6). The finish matches the rule: timer counts on, final time 2:39.85 = 2:09.85 + 0:30. Guide test also 0 differences on V11JUNC and V12FORK (junctions, forks). Not compared: the penalty digits for the same shortcut.
