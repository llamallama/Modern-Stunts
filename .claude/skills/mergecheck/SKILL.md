---
name: mergecheck
description: "Review the current branch before a merge for hacks, workarounds, unreadable code, work repeated per pixel or per frame and drawing work that can't be seen, against CLAUDE.md's rules. Only when the user types /mergecheck."
disable-model-invocation: true
---

# Merge check

Review the current branch's changes against main:

```
git diff main...HEAD -- . ':(exclude)*.md' ':(exclude)*.uid' \
  ':(exclude)native/third_party' ':(exclude)game/sim/bto_data.gd'
```

The writing skills cover prose, so the diff leaves out Markdown. It also
leaves out Godot's `.uid` files, vendored code, and `bto_data.gd`, which
`tools/gen_bto.py` generates.

## Run it

Split the diff into groups of about 800 changed lines each. Keep a folder's
files in one group, and never split a file. Use at most six groups; a
smaller diff needs fewer. Give each group to its own Opus agent, all started
in one message so that they run at the same time. No agent wrote the code,
so each reads it fresh. Hand each agent its group's diff, the list of every
file that the whole diff changes, this file's rules, and the repository path.

Each agent judges only the lines that its group adds or changes. It reads the
repository with Read, Grep and Glob to check each fact that its findings rest
on: callers, signatures, call order and values. It checks only the facts
behind its own findings.

When all agents are done, merge their findings and drop any duplicates.
Then assess each finding yourself, once, must fix and advice alike. Read
the code that it rests on, and mark it confirmed, not confirmed, or already
on main. Drop advice that does not hold. Report the rest with those marks.
The review only reports. Fix nothing unless the user asks.

Run two rounds at most. The first round reviews the whole diff. When the
user asks for fixes, make them, then start the second round at once without
waiting to be asked. It reviews only the lines that the fixes changed.
Stop when a round finds no must-fix item. Advice alone never starts another
round.

## Rules

These come from CLAUDE.md:

- No hacks or workarounds. When an engine or API limit blocks the clean way,
  stop and name the limit and the clean options before building around it.
- Code a person can read: clear names, no dead or debug code, comments of at
  most two lines of at most 80 characters, and nothing that only makes sense
  with the conversation that wrote it.
- Never compute per pixel or per frame what can be computed once and looked
  up.
- Don't make the computer do drawing work whose result you can't see.

Each of these is a hack or workaround:

- a special case, or two methods joined by a threshold, where one general
  method would do.
- a magic offset, box or number tuned to make something look right.
- behaviour faked around a missing engine or core capability.
- a test switch or debug code left in.
- plugin behaviour placed in core code, which may gain only general plugin
  API.
- a comment that admits a workaround.

Code that a real engine limit forces still counts. Name the limit.

These are not hacks:

- In view-only plugin code, where the plugin's `plugin.cfg` `layers` holds
  only `view`, a named constant for a matter of taste, such as a distance, an
  angle or an easing speed, whose comment says that it is a design choice.
- Sampling a query at a named spacing.

A number that hides a bug, or that is tuned to make a broken picture look
right, is still a hack, whatever its comment says.

## The answer

Sort each finding as must fix or advice:

- **Must fix.** A confirmed bug, such as wrong behaviour, a crash, or broken
  determinism or replays. Also a confirmed hack or workaround as defined
  above, work repeated per pixel or per frame that could be computed once
  and looked up, and drawing work whose result you can't see.
- **Advice.** Readability points, smaller design notes, and anything the
  agent could not confirm.

Each finding says where it is (file and line), what is
wrong, and the clean way.

No word salad for the report.
