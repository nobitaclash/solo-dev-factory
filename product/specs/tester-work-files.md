# Keep testers' working files out of commits

- **Slug:** tester-work-files
- **Status:** Approved (2026-12-31)
- **Risk:** medium (changes where testers write and how the tester write lock is switched on; a mistake could leave the lock on, or hide a report from Git)
- **Direction:** not needed

## Problem

A tester in `/quality-loop` may only write under `reports/quality-review/`, so its drive scripts, measurement files and screenshots land next to its report. Nothing says which of those files are deliverables. On the first live run (FloraMax, one tester, one screen) the round folder held 1 report, 4 scripts, 4 data files and 42 screenshots (14 MB). Committed as they were, the scripts failed the project's own check (`scripts/check-all.sh`, lint step: import order, formatting), and the owner did not want the screenshots in the repository. Both had to be removed by hand before the pull request.

## What it does

1. A round has two kinds of files. Deliverables: the three reports, the consolidated report, the fix and verification reports. Working files: everything a tester produces to get there (scripts, data, screenshots, logs), kept in `reports/quality-review/round-NN/work/`.
2. One command switches a testing window on and off: `.claude/hooks/tester-lock.sh on <round>` and `.claude/hooks/tester-lock.sh off`. `on` creates the round folder with its `work/` subfolder, makes sure `reports/quality-review/.gitignore` ignores `round-*/work/` and `TESTING-LOCK`, and creates the lock marker. `off` removes the marker. `/quality-loop` uses this command instead of creating and deleting the marker by hand.
3. The ignore file is created when missing. When the project already has one there, only the missing lines are added; the owner's lines stay.
4. Each tester is told to put scripts, data and screenshots under `work/` of its round and to cite screenshots by file name. The report format says cited screenshots are local evidence: they stay on the machine that ran the round unless the owner asks for them to be committed.
5. Because working files are ignored by Git, a commit of a round holds only the deliverables, and a linter that respects Git's ignore rules skips them.
6. `tester-lock.sh status` says whether the lock is on and for which round.

## Out of scope

- Configuring a project's linter. A linter that does not follow Git's ignore rules still sees `work/`; the README says to exclude `reports/` in that case.
- Cleaning up or archiving old `work/` folders.
- Enforcing where a tester writes inside `reports/quality-review/` (the lock still allows the whole folder).
- Uploading screenshots anywhere, or attaching them to the pull request.
- Changing what the lock hook blocks.

## Biggest assumption

That evidence kept only on the machine that ran the round is acceptable: a reviewer of the pull request sees screenshot names, not screenshots. Earliest test: the owner reads the FloraMax round report without the images and says whether the findings can be acted on.

## Acceptance scenarios

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | Installed repo (web pack), no `reports/` folder | `.claude/hooks/tester-lock.sh on 3` | Exit 0; `reports/quality-review/round-03/work/` exists; `reports/quality-review/TESTING-LOCK` exists and names round 3; `reports/quality-review/.gitignore` exists |
| AC-2 | After AC-1, files created at `round-03/mobile-review.md`, `round-03/work/drive.mjs`, `round-03/work/screenshots/a.png` | `git status --porcelain --untracked-files=all` | Lists `mobile-review.md`; lists neither file under `work/`, nor `TESTING-LOCK` |
| AC-3 | After AC-1 | A Write to `src/app.tsx` and one to `reports/quality-review/round-03/work/drive.mjs` through the registered hooks | The first is blocked, the second allowed |
| AC-4 | Lock on | `tester-lock.sh off`, then a Write to `src/app.tsx` | Exit 0; the marker is gone; the write is allowed; `round-03/work/` and its files are still there |
| AC-5 | `reports/quality-review/.gitignore` already holds the owner's line `notes.txt` | `tester-lock.sh on 1`, twice | The owner's line is still there; each of the two kit lines appears exactly once; the file is unchanged by the second run |
| AC-6 | (edge) Round given as `7`, `07` and `12` | `tester-lock.sh on <round>` | Folders `round-07`, `round-07`, `round-12` |
| AC-7 | (failure path) Round missing, `0`, `abc`, or `../x` | `tester-lock.sh on <value>` | Exit non-zero; usage message; no marker, no folder created outside `reports/quality-review/` |
| AC-8 | (failure path) Lock already on for round 2 | `tester-lock.sh on 3` | Exit non-zero; the message says the lock is on for round 2 and how to lift it; the marker still names round 2 |
| AC-9 | Lock off | `tester-lock.sh off` | Exit 0; says the lock was not on |
| AC-10 | Lock on for round 3, then off | `tester-lock.sh status` in each state | Says on and names round 3; says off |
| AC-11 | `./install.sh <repo> --pack none`; and a web pack install followed by `--uninstall` | Check the script | Not installed with the core alone; installed and executable with the web pack; removed by uninstall; a `reports/` folder made by a run is left alone by uninstall |
| AC-12 | The installed `/quality-loop` skill, its report format, and the three tester agents | Read their text | The skill switches the lock with `tester-lock.sh on` and `off`, also when a tester fails; the report format names `work/` and says screenshots there are local evidence; each tester is told to put scripts, data and screenshots under `work/` |
| AC-13 | (live) FloraMax, lock on with the script | A tester reviews one screen; then `git status` and the project's lint | The round's only untracked path is the report; lint exits 0 with the working files present; recorded in the PR |

## Data and compatibility

A round's layout changes: screenshots move from `round-NN/screenshots/` to `round-NN/work/screenshots/`. Rounds written by the current version keep their old layout and are not touched. A project whose `reports/quality-review/` was committed before gets a new `.gitignore` there on the next run; it hides nothing that is already tracked. Rollback: revert the commit and delete the `.gitignore`.

## Cost and dependencies

None.

## Open questions

None.
