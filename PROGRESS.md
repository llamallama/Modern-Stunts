# Progress

What is finished and what comes next. Finishing a feature adds one line under "Done" and rewrites "Next"; how it was built goes in commits and code comments and deviations in `CLAUDE.md`.

## Done
- Data: packed files, resource archives, shapes, palette, fonts, 2D sprites, tracks; original cars and custom cars from `cars/` (3SH, H3D).
- Track: every element and terrain type, hill roads, border fences, warning signs, animated paints, horizon and clouds.
- Cars: drawn with Chocolate Stunts' rules (decals, lines, wheels, shadow, dither hatch); brake lights; crash explosion and debris; knocked-over signs.
- Physics: wheels, planes, walls and collisions match the original's `update_player_state` on every element and terrain; engine, gears, steering and grip ported.
- Race start: truck ramp sequence, waiting at the start line with "Fasten your Seatbelt!".
- Cameras: the original's four modes (match its code), dashboard toggle.
- Cockpit: dashboard and gauges, steering wheel, windscreen cracks, sinking water.
- Race: timer; path tracking and penalties (match the original's `player_op`); turn arrows, Wrong Way and penalty text (pixel-exact against the original); finish with the final time.
- Debug: free camera, recorder and replay, picture captures, headless checks.

## Next
Not chosen yet; the user picks. Known gaps: opponents, menus, the evaluation screen, sound, the original's replays, speed/steering/grip checked against the original.

Not yet compared with the original (worth doing when the area is next touched): speed, gears, steering and grip; loops and corkscrews driven; water and coast; the sky and ground colours per scenery; the tunnels' and highway's look; the screens, menus and sound once built.
