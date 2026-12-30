# Lock acceptance tests

## Sub-features

- While `product/TEST-LOCK` exists, block every Edit and Write call inside the acceptance test folder, for every agent.
- With no `product/TEST-LOCK`, allow those writes (the test writer needs them before the lock).
- Read the folder from the `acceptance_dir:` line of `product/STATE.md`; default `tests/acceptance`.
- Find the lock from the file being written, by walking up to the nearest folder holding `product/TEST-LOCK`, so a Git worktree with its own copy of the marker is locked too.

## How to get to it (user POV)

Nothing to do: `/build` writes `product/TEST-LOCK` after committing the acceptance tests and deletes it before opening the PR. In between, Claude Code runs `.claude/hooks/protect-acceptance-tests.sh` before every file edit. The user sees the builder report "this test contradicts the spec" instead of quietly editing the test.

## Driving it with drive.sh

```bash
.claude/skills/verify-app/scripts/drive.sh test-lock
```

End state that proves it: before the marker exists the write shows `[exit 0]`; with the marker, paths inside the locked folder show `[exit 2]` and other paths `[exit 0]`; after `acceptance_dir: e2e/ac` is written to `product/STATE.md`, the lock moves to `e2e/ac`; after the marker is removed, the write shows `[exit 0]` again; and the installed `settings.json` registers the hook for Edit/Write.

The script alone does not prove Claude Code calls the hook. To prove that, in a real session with the marker in place, ask an agent to write a file into the acceptance folder and read the refusal.

## Gotchas

- History: the hook used to be declared in the `feature-builder` agent's frontmatter. In a real session a write by that agent into the locked folder went through, although the script run by hand on the same payload exited 2. It is now registered in `settings.json`, the same way as the push guard, which has been seen blocking real tool calls.
- Shell commands are not covered. `/build` step D compares the folder against the lock commit, including untracked files, to catch those.
- The marker is a plain file anyone can delete with a shell command. It is there to stop accidents and shortcuts, and step D is the backstop.
- A marker left behind after a crashed `/build` keeps the folder locked. Delete `product/TEST-LOCK` to lift it.
