# Working rules

This is a KoLmafia script project for Kingdom of Loathing, written in ASH.

- Edit files in this repository only. Never edit the copies in the live
  KoLmafia folder (`%USERPROFILE%\OneDrive\Desktop\KoLMafia`); they are
  overwritten by `git update` and by deploys.
- Keep KoLmafia's install layout: `scripts/`, `relay/`, `ccs/`, `data/`.
- To try a change in the game before pushing, run `..\deploy.ps1 <Project>`
  from this folder's parent. It refuses to overwrite hand-edited live files.
- Scripts here can spend Meat, adventures and limited daily resources. Do not
  run them against the live game unless the user asks.
- Per-character state files and KoLmafia data files (`modifiers.txt`,
  `equipment.txt`, session logs) do not belong in the repository.
- Run `tests/test-doombo.ps1 -Jar <KoLmafia jar>` before committing script changes.

