# Block pushes to main

## Sub-features

- Block `git push` whose destination is `main` or `master`, including `HEAD:main`.
- Block force pushes (`-f`, `--force`, `--force-with-lease`, `+ref`).
- Block a bare `git push` while the current branch is `main` or `master`.
- Allow every other command, including text that merely contains "git push".

## How to get to it (user POV)

Nothing to do: once installed, Claude Code runs `.claude/hooks/block-main-push.sh` before every Bash tool call. The user sees the agent push a branch and open a PR instead.

## Driving it with drive.sh

```bash
.claude/skills/verify-app/scripts/drive.sh push-guard
```

End state that proves it: in `transcript.txt`, each blocked command shows `[exit 2]` with a "Blocked:" message, and each allowed command shows `[exit 0]`.

## Gotchas

- The hook inspects command segments that start with `git`. A push hidden inside `bash -c "..."`, an alias or a script is not seen.
- Only branches literally named `main` or `master` are protected.
- The bare-push check reads the current branch of the directory the hook runs in.
