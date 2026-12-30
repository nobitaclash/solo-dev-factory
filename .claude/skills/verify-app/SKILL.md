---
name: verify-app
description: How to run and prove solo-dev-factory itself - the installer CLI and the hook scripts. Use whenever you need to check that the installer or a hook behaves correctly, reproduce a bug in them, or capture evidence for a PR in this repo.
---

# Verify solo-dev-factory

This repo ships no server and no UI. Its users touch two surfaces:

1. **The installer CLI**: `./install.sh <repo> [--pack web|none]` and `./install.sh --uninstall [--dry-run] <repo>`, run by a person in a terminal.
2. **The hooks**: shell scripts Claude Code runs with a JSON payload on stdin. Exit code 0 allows the tool call, exit code 2 blocks it and the message on stderr is shown to the agent.

The skills and agents are markdown read by Claude Code. They cannot be driven from a script; the only automated check on them is the frontmatter test in `tests/run.sh`.

## Launch

Nothing to build or start. Requirements: `bash`, `python3`, `git`. Every drive runs against a throwaway repo under `mktemp -d`, so any number can run side by side.

## Doctor

```bash
./tests/run.sh
```

Read-only for the repo (it works in a temp folder it removes itself). It must end with `All tests passed.` If it does not, stop: the checkout is broken, and anything you drive would prove nothing.

## Drive

Use the helper. It creates a fresh Git repo in a temp folder, drives one feature the way a user or Claude Code would, and writes evidence.

```bash
.claude/skills/verify-app/scripts/drive.sh install          # run the installer into an empty repo, twice
.claude/skills/verify-app/scripts/drive.sh install-merge    # run it into a repo that already has .claude/settings.json
.claude/skills/verify-app/scripts/drive.sh uninstall        # install next to the user's own files, edit one file, dry run, uninstall
.claude/skills/verify-app/scripts/drive.sh push-guard       # feed git push commands to the installed hook
.claude/skills/verify-app/scripts/drive.sh test-lock        # feed file paths to the installed acceptance-test lock
.claude/skills/verify-app/scripts/drive.sh tester-lock      # feed file paths to the installed tester write lock (web pack)
```

Each drive uses the **installed copy** inside the temp repo (`<temp>/.claude/hooks/...`), not the source under `core/` or `packs/`, because that is what a user runs.

To drive a hook by hand:

```bash
printf '{"tool_input":{"command":"git push origin main"},"cwd":"%s"}' "$PWD" | .claude/hooks/block-main-push.sh; echo "exit=$?"
printf '{"tool_input":{"file_path":"tests/acceptance/a.spec.ts"},"cwd":"%s"}' "$PWD" | CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/protect-acceptance-tests.sh; echo "exit=$?"
```

This repo installs the core only, so pack hooks are not under `.claude/hooks/`; drive those from `packs/web/hooks/` or through `drive.sh`.

## Evidence

The helper writes to `verify-evidence/<feature>-<timestamp>/` at the repo root (ignored by Git) and prints the path:

- `transcript.txt`: every command run and its output and exit code.
- `tree.txt`: the files present in the target repo afterwards.
- `settings.json`: the target's merged settings, for the installer drives.

Proof standard: show the command, its exit code, and the resulting state on disk. An exit code alone is not proof that the right files or settings exist. For a PR, paste the relevant lines of `transcript.txt`.

## Cleanup

The helper removes the temp repo it created when it exits, including on failure. It never touches `verify-evidence/`. Nothing else is started, so there are no processes to stop.

## Helpers

- `scripts/drive.sh <feature>`: described above. Exit code 0 means the drive completed and every expectation held; non-zero means an expectation failed, and `transcript.txt` says which.

## Feature map

See [features/README.md](features/README.md).
