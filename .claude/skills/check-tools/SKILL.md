---
name: check-tools
description: "Rules for Modern Stunts check tools and tests. Use before you write or change anything in tools/ or game/tools/, a run_tests.sh job, or a scenario or input script that a tool runs."
---

# Check tools

- A check reads the thing it names and fails when that thing is wrong.
- A check fails when its run never reaches the case it tests (`NEED`).
- A case tests a rule, not a tuned value or wall-clock speed.
- A wait loops until its event happens. Never pause for a fixed time.
- Every wait and blocking call has a timeout, and the timeout is its only limit. A timeout is a failure.
- A tool stops at its first error.
- A tool deletes only the files it writes.
