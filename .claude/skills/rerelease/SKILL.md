---
name: rerelease
description: "Merge this session's branch into main and republish the current release on main, keeping or amending its notes. Only when the user types /rerelease."
disable-model-invocation: true
---

# Rerelease

1. Merge this session's feature branch into main, if it has one.
2. Save the current release's tag, title and notes (`gh release view`).
3. Delete the release and its tag, locally and on GitHub. Tag main again
   with the same name, then push main and the tag.
4. While the release build runs, ask whether to keep the old notes or add
   a line for each new merge a player would notice.
5. When the build is done, put back the title and the chosen notes
   (`gh release edit`).
