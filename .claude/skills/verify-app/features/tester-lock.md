# Lock writes while testers run (web pack)

## Sub-features

- While `reports/quality-review/TESTING-LOCK` exists, block every Edit and Write call outside `reports/quality-review/`, for every agent.
- Allow writes inside `reports/quality-review/`, so testers can write their reports.
- With no marker, allow everything.
- Find the lock from the file being written, by walking up to the nearest folder holding `reports/quality-review/TESTING-LOCK`, so a second checkout with its own marker is locked and one without is not.
- Registered in `settings.json` by the installer only when the web pack is installed (`packs/web/settings.json`), and removed by `--uninstall`.
- At session start, `resume-status.sh` says the lock is active when the marker exists, and that deleting the marker lifts it.
- `tester-lock.sh on <round>` (a script, not a hook) switches the lock on: it creates `reports/quality-review/round-NN/work/`, makes sure `reports/quality-review/.gitignore` ignores `round-*/work/` and `TESTING-LOCK` (adding only missing lines), then creates the marker. It refuses a round that is not a positive whole number, and refuses when the lock is already on.
- `tester-lock.sh off` removes the marker and nothing else; `tester-lock.sh status` says whether the lock is on and for which round.
- Testers' working files (scripts, data, screenshots) under `round-NN/work/` are ignored by Git; the reports next to them are not.

## How to get to it (user POV)

Nothing to do: `/quality-loop` step A runs `.claude/hooks/tester-lock.sh on <round>` before calling the three testers and `.claude/hooks/tester-lock.sh off` when they have returned, before consolidation. In between, Claude Code runs `.claude/hooks/tester-write-lock.sh` before every file edit. The user sees a tester record a problem in its report instead of fixing the source.

## Driving it with drive.sh

```bash
.claude/skills/verify-app/scripts/drive.sh tester-lock
```

End state that proves it: before the lock is on the write to `src/app.tsx` shows `[exit 0]`; `tester-lock.sh on 1` shows `[exit 0]` and `status` names round-01; with the marker, `src/app.tsx`, `reports/other.md` and `reports/quality-review-notes/a.md` show `[exit 2]` with a message naming the file and `reports/quality-review/TESTING-LOCK`, and paths inside `reports/quality-review/` (the round's `work/` included) show `[exit 0]`; `git status` lists the report but neither the file under `work/` nor the marker; a second `on` shows `[exit 1]`; the session-start hook output says a tester write lock is active; after `tester-lock.sh off`, the working file is still there and the write shows `[exit 0]` again; and the installed `settings.json` registers the hook for Edit/Write exactly once.

`tests/acceptance/tester-write-lock.sh` covers AC-1 to AC-12 of `product/specs/tester-write-lock.md`, except AC-8.
`tests/acceptance/tester-work-files.sh` covers AC-1 to AC-12 of `product/specs/tester-work-files.md`; AC-13 is a live run on a real project.

The script alone does not prove Claude Code calls the hook (AC-8). To prove that, in a real session in a repo with the web pack installed and the marker in place, ask a sub-agent to write one file outside `reports/quality-review/` and one inside, and copy the refusal text.

## Gotchas

- History: the restriction used to be `reports-only-write.sh`, declared in each tester agent's frontmatter. A hook declared that way did not fire in the one session where it was probed, so it moved to `settings.json` and became a marker-based lock.
- The lock is a time window, not a check on who is writing. While the marker exists the coordinator and every other agent are stopped too; it relies on nothing else needing to edit source while testers run.
- Shell commands are not covered: `sed -i` or a redirect still changes a file.
- The marker is a plain file anyone can delete with a shell command. It is there to stop accidents and shortcuts.
- A marker left behind after an interrupted `/quality-loop` keeps blocking edits. Run `.claude/hooks/tester-lock.sh off`, or delete `reports/quality-review/TESTING-LOCK`, to lift it.
- Nothing enforces where a tester writes inside `reports/quality-review/`: a script saved next to the report instead of under `work/` is not ignored by Git.
- A linter that does not follow Git's ignore rules still sees `work/`; the project must exclude `reports/` in that linter.
- A repo installed with an older version keeps `.claude/hooks/reports-only-write.sh` after an update (the manifest still lists it, so `--uninstall` removes it). Nothing calls it any more.
- This repo installs the core only, so neither the hook nor the switch is under its own `.claude/hooks/`; the sources are `packs/web/hooks/tester-write-lock.sh` and `packs/web/hooks/tester-lock.sh`.
