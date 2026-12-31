# Resume state at session start

## Sub-features

- Print the first 40 lines of `product/STATE.md` when it exists.
- Name the project settings that differ from the defaults (`acceptance_dir`, `specs_dir`, `direction_dir`, `check_command`), as `.claude/hooks/project-settings.sh` resolves them from the lines above the table in `product/STATE.md`; print that script's error when a setting is refused.
- Print the first 40 lines of `reports/quality-review/STATUS.md` when a quality run is unfinished.
- Say that the acceptance test lock is active when `product/TEST-LOCK` exists, and that deleting the marker lifts it.
- Say that a tester write lock is active when `reports/quality-review/TESTING-LOCK` exists, and that deleting the marker lifts it.
- Print nothing when none of these exists.

## How to get to it (user POV)

Open a new Claude Code session at the repo root. The saved state is already in context, so "continue" or `/next-step` works without pointing at any file.

## Driving it by hand

```bash
CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/resume-status.sh
CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/project-settings.sh   # the four resolved settings, one per line
```

End state that proves it: the output contains the lines of this repo's `product/STATE.md`, or is empty in a repo without one.

## Gotchas

- Whether the output reaches the model's context can only be seen in a real session.
- Long state files are cut at 40 lines; the settings summary is not, it reads every line above the table.
