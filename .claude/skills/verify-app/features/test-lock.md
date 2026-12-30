# Lock acceptance tests

## Sub-features

- Block the `feature-builder` agent's Edit and Write calls inside the acceptance test folder.
- Read the folder from the `acceptance_dir:` line of `product/STATE.md`; default `tests/acceptance`.
- Apply the same relative path inside a Git worktree.

## How to get to it (user POV)

Nothing to do: during `/build`, Claude Code runs `.claude/hooks/protect-acceptance-tests.sh` before the builder's file edits. The user sees the builder report "this test contradicts the spec" instead of quietly editing the test.

## Driving it with drive.sh

```bash
.claude/skills/verify-app/scripts/drive.sh test-lock
```

End state that proves it: paths inside the locked folder show `[exit 2]`; other paths show `[exit 0]`; after `acceptance_dir: e2e/ac` is written to `product/STATE.md`, the lock moves to `e2e/ac` and `tests/acceptance` is no longer locked.

## Gotchas

- The hook is declared in the `feature-builder` agent's frontmatter. Whether Claude Code actually fires it for that agent has not been observed in a real `/build` run yet.
- Shell commands are not covered. `/build` step D compares the folder against the lock commit to catch those.
- Any path containing `/<acceptance_dir>/` is treated as locked, wherever it is.
