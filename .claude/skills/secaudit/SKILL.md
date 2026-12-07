---
name: secaudit
description: "Security audit-and-fix pass on Modern Stunts with a reviewer swarm, under a time and token limit, for user-submitted plugins, cars, tracks and replays. A whole-codebase pass only when the user types /secaudit DURATION TOKENS. /secaudit diff BRANCH audits one branch, only when the user types it."
argument-hint: "DURATION TOKENS (for example 4h 150M: run time, token cap with cache reads included), or diff BRANCH [DURATION TOKENS]"
---

# Security audit

`$ARGUMENTS` is the run time, then the token cap. Ask for a missing one. When
it starts with `diff`, follow the diff mode below instead. Write the start
time, stop time and cap in the ledger first. Count tokens with
`python3 .claude/scripts/tokens.py START SESSION_ID` (epoch seconds, then this
session's id).

## Diff mode

`/secaudit diff BRANCH [DURATION TOKENS]` audits the commits that one branch
adds to main. The user runs it. Without DURATION and TOKENS, the limits are
20 minutes and 20M tokens.

1. Find the commits to audit. Walk `git rev-list BRANCH` from the tip for the
   newest commit with a stamp in `$(git rev-parse --git-common-dir)/secaudit/`.
   With one, audit `git rev-list STAMPED..BRANCH --not main`, the commits
   since the stamp that main lacks. Without one, audit `git diff main...BRANCH`.
2. Work on the branch's own worktree, with a ledger in
   `scratch/secaudit-ledger/diff-BRANCH.md`. The rules, the threat model and
   the agent models of the full pass apply.
3. Run a round: one reviewer and one skeptic for each area that the diff
   touches, an attack for each confirmed weak spot, and fixes committed on the
   branch. Run `test_attacks` and `test_bad_files`. When the diff changes a
   reader, run the differential check of the branch against main. When it
   adds a reader, fuzz it.
4. Repeat until a review round finds nothing new. A fix commit moves the tip,
   so audit the fix commits in the next round.
5. Run `python3 .claude/scripts/secaudit_stamp.py --passed BRANCH`, then
   tell the user what the audit found and fixed.
6. Clean up as the Cleanup section says.

A later commit on the branch needs a new stamp, and step 1 limits that audit to the new commits. The skill
is untracked, so the stamp can be written only in this checkout and its
worktrees.

## Threat model

Every downloaded plugin, car, track and replay is written by an attacker. Rate
findings by what the file can do, worst first:

1. Run code, or write outside the game's folders.
2. Read the player's files and send them anywhere.
3. Crash or hang the game, or fill the disk or memory.
4. Change another plugin's data, a race result, a high score or a replay.

A regression is a finding too: valid input that main accepts and the audit
branch refuses or reads differently.

## Setup

Load the `stunts-plugins` skill before any other work. Worktrees have no
`.claude/` folder, so tell every agent to read the skills from the main
checkout: `.claude/skills/stunts-plugins/SKILL.md` and this file.

1. Create the worktree with `git worktree add -b secaudit scratch/secaudit main`.
   If `secaudit` exists, continue on it, and start a new ledger file.
2. Ask the other sessions (`ListAgents`) which files they own, and skip them.
3. Keep the ledger in `scratch/secaudit-ledger/`, with a checkpoint line.
4. Copy the main checkout's `cars/`, `roms/` and `game/bin/` into the worktree.

## Rounds

Each round runs five steps:

1. **Review.** One reviewer per area reads the code and lists weak spots. A
   skeptic confirms or refutes each one. The fuzzers and the differential
   check also run, and each problem they show is a finding for the skeptic.
2. **Attack.** An attacker per area writes a proof-of-concept file (plugin,
   car, track, replay or archive) for each confirmed weak spot, and runs it
   headless against the game. An attack may only touch a marker file in
   `scratch/secaudit/attack-target/`. A weak spot no attack can use stays a
   design finding.
3. **Defend.** Fixers change the code until every working attack fails, with a
   message and no crash. A verifier who did not write a fix checks it.
4. **Diff.** Before a fix merges, run the differential check on its worktree.
   A valid file that main accepts and the fix refuses or reads differently
   sends the fix back.
5. **Prove.** Each attack moves into `game/tools/test_attacks.gd` as a case that
   must fail, and the whole set runs again.

Repeat the rounds until a review round finds nothing new. A round that only
redoes rejected fixes does not count as a review round.

Fuzz every reader of a downloaded format: mutate the real game files (bit
flips, cuts, swapped and repeated chunks, huge counts) and run each through its
reader headless, with a time limit. A crash, hang or engine error is a finding.

## Differential check

`.claude/skills/secaudit/diff_readers.sh MAIN_WORKTREE AUDIT_WORKTREE OUT`
runs `diff_readers.gd` in both worktrees on the same files and compares the
results. The files are the real game files, the repository's tracks, cars and
plugins, sampled Chocolate replays, plugin archives made by common zip tools
and by `PCKPacker`, and fuzzed copies of all of them. For each file and
reader, the script records one of these results:

- The file is refused.
- The file reads, with a hash of what the reader returned.
- The reader logged an engine error, or ran over its time limit.

`OUT/report.txt` lists every file where the two worktrees differ:

- **Refused only on the audit branch.** For a valid file, this is a
  regression. For a fuzzed file, the skeptic decides.
- **Reads differently.** This is a regression unless the change is a
  deliberate fix.
- **Refused only on main.** This is a behavior change for the user's list.

## Areas

- **Plugin code.** List what a plugin can reach: `OS`, `FileAccess`,
  `DirAccess`, `HTTPRequest`, `load()`, `ClassDB`, `Engine`, `get_tree()` and
  core private code. Report the missing sandbox as a design finding for the
  user; don't build one.
- **Archives and paths.** Plugin archives mounted into `res://`, plugin data
  folders, `.TRX` and `.RPX` sidecars, typed file names, launch flags and
  `settings.cfg`: `..`, absolute paths, symbolic links, a file that replaces a
  core script, writes outside the chosen folder.
- **Untrusted data.** `load()` or `ResourceLoader` on a downloaded `.tres`,
  `.res` or `.tscn` runs its scripts. Check `str_to_var`, `bytes_to_var`,
  `ConfigFile` and `JSON` for objects.
- **Readers and native code.** Every reader of a downloaded format and
  `native/src/`: out-of-bounds access, integer overflow, huge allocations,
  endless loops.
- **Sound emulation.** The translated drivers (`bto_vm.gd`, `bto_core.cpp`),
  the OPL chip (ymfm, `opl2.cpp`), Munt and the sound plugin API, fed with
  hostile `.KMS` songs, voice files, MIDI from plugins and plugin sound
  backends: memory outside the VM's, the audio thread hung or crashed.
- **What players share.** Replays, tracks, recordings and `.RPX`/`.TRX`
  sidecars a player sends out: absolute paths, the username, the plugin list.
- **Release builds.** Attack a release export (`RELEASE=1 ./build.sh Linux`):
  debug-only flags, tools and captures must be off.
- **Third-party code.** godot-cpp, Munt, ymfm, the podman image and the Python
  tools: list each version and its known vulnerabilities.
- **Network.** Once the game downloads anything: TLS, download location, size
  limits.
- **The audit's own code.** Code that an earlier pass wrote gets a fresh
  review as new code, not only a check of its fix.

## Rules

- Reviewers, attackers and fixers: Sonnet. Skeptics, verifiers and the lead:
  Opus. At most 12 agents per round.
- A finding names a file and line, the attacker's file or action, and what the
  attacker gets.
- Compare the audit branch with main only. Other branches and worktrees are out
  of scope.
- When a fix trades security against valid input, the user decides. Ask before
  the fix round, with the options and a recommendation.
- When a request could be read more than one way, ask. Never narrow or widen
  the scope on a guess.
- Attack files stay in `scratch/secaudit/attacks/`. No attack reaches outside
  the worktree, the network or the player's real game folder.
- One worktree per fix group, branched from `secaudit`, with `cars/`, `roms/`,
  `game/bin/` and, for a native change, `native/third_party/` copied in. A
  rejected fix is redone and checked again.
- Merge each accepted fix branch into `secaudit`, then delete its worktree and
  branch, so all the audit's changes stay on one branch.
- Sanitize all user input: typed names and text, launch flags, settings, and
  every value read from a downloaded file. Valid input from the original game
  must still work.
- A refused file shows a message, never a crash. Add a `test_bad_files` case for
  each reader fix.
- A time limit in a test must hold on a loaded machine: 10 seconds, or a
  multiple of a plain file's time.
- Don't touch a worktree while a full run reads it.
- Keep apostrophes out of single-quoted strings in workflow scripts.

## Checks

After each fix: `check_scripts`, `test_bad_files`, `test_attacks`, the
differential check, and `ONLY="^core_names$"` after a plugin change.

At the end, run the full regression suite on `secaudit` against main. Run the
steps one at a time, with nothing else running:

1. Build a debug export of `secaudit` and one of main.
2. Run `check_scripts`, then `tools/run_tests.sh full`.
3. Run `tools/replay_corpus.sh`, then `PLUGINS=path tools/replay_corpus.sh`.
4. Run `tools/render_check.sh` with each build, then `tools/compare_pictures.sh`
   on the two picture folders.
5. Run `tools/screen_check.sh` on the `secaudit` build.
6. Run every `tools/editor_compare/runner.py` scenario in DOSBox once, then
   with each build, and `compare.py` for each.
7. Run the differential check.

On a failure, stop and tell the user. Don't fix anything or commit until the
user answers. Launch the game for the user once at the end.

## Limits

Check the clock and the token count after every round. At the stop time or the
cap, finish the round's commits and report. The user can drop the time limit;
then the pass stops when a review round finds nothing new or at the cap.

## Report

The report lists the attacks that worked, what is fixed, partly fixed and
left, the design findings for the user, and the tokens and time. Before
`secaudit` merges into main, give the user a one-page list of behavior
changes: everything main accepts that `secaudit` refuses or reads
differently, and everything `secaudit` accepts that main refused. A full
report, when asked for, is a local HTML page in `scratch/secaudit-ledger/`,
run through `/technical-writing`.

## Cleanup

Clean up once every fix is applied: in diff mode after the stamp, in a full
pass after `secaudit` merges into main. Delete the run's ledger files and
output in `scratch/secaudit-ledger/`, and the folder once it is empty. A full
pass also deletes `scratch/secaudit/` with its attacks, and the `secaudit`
branch. Delete only literal paths, never with a wildcard.
