---
name: build
description: Build a feature from an approved spec - acceptance tests are written first and locked, a separate agent implements against them, the result is verified independently, and a PR is opened. Stage 3 of the pipeline.
argument-hint: "<spec slug>"
disable-model-invocation: true
---

# Stage 3: Build

Spec to build: `$ARGUMENTS`

Read `.claude/skills/next-step/pipeline.md` first (stages, STATE.md, rules).
Run `.claude/hooks/project-settings.sh` to get `specs_dir`, `direction_dir`, `acceptance_dir` and `check_command`. If it exits non-zero, stop and show its message.
Run `.claude/hooks/project-rules.sh build` and follow what it prints, the project's own rules: they win over this skill, except over the kit's locks, guards and the user's approvals (pipeline.md). If it exits non-zero, stop and show its message.
You coordinate: hand work to sub-agents, verify it yourself, and take no agent's self-report as proof.

## Entry conditions

- `<specs_dir>/<slug>.md` has `Status: Approved` and no open question that affects an acceptance scenario.
- `<direction_dir>/<slug>/CHOSEN.md` exists, or the spec says `Direction: not needed`.
- If a condition is missing, stop and name the command to run first.

## A. Prepare

- Work on branch `feature/<slug>`, synced with the latest main.
- If `.claude/skills/verify-app/SKILL.md` exists, use it to launch and drive the app in step D. If not, tell the user `/verify-setup` should be run first, then carry on.
- Run the existing build, lint, type check and tests and record the starting results. Mark pre-existing failures as pre-existing.
- First build in this project: pick the `acceptance_dir` that fits how the project organizes tests and write it in `product/STATE.md`.

## B. Write acceptance tests first, then lock them

Call the `acceptance-test-writer` sub-agent. Give it: the spec path, `CHOSEN.md` if present, `acceptance_dir`, and the test tooling the project uses.

When it returns, check for yourself:
- Every `AC-n` in the spec has at least one test with that ID in its name. Send it back if any is missing.
- Run the tests: they must **fail because the feature does not exist**, not because of syntax or configuration.
- The tests check behavior the user sees, not implementation detail.

Commit them alone as `test(<slug>): acceptance tests`. Then turn the lock on:
- write `product/TEST-LOCK` with two lines, the slug and that commit's hash;
- record the hash in STATE.md, "Next action" column, as `test lock: <hash>`;
- commit both.

While `product/TEST-LOCK` exists, a project hook blocks every file edit inside `acceptance_dir`, yours included.

## C. Implement

Call the `feature-builder` sub-agent (one code-writing agent at a time). Give it: the spec, the chosen direction, `acceptance_dir`, and the list of failing tests.

When it reports that a test is wrong, compare with the spec:
- The test contradicts the spec: with no builder running, delete `product/TEST-LOCK`, fix the test, commit it separately, then write the marker again
  with the new hash and record the reason and the new hash in STATE.md.
- The spec is ambiguous or a scenario needs to change: stop and ask the user. The contract is not yours to change.

## D. Verify independently

Do this yourself after the builder reports done:

1. `git diff <lock hash> -- <acceptance_dir>` is empty and `git status --porcelain -- <acceptance_dir>` is empty (a new untracked file is a change too),
   apart from test fixes you recorded in step C. This is what catches edits made through shell commands. Any unrecorded change is a failure: back to step C.
2. Build, lint, type check, the full test suite. Compared with the starting results: no new failures.
   When `check_command` is set, run it too, from the repo root, in addition to the acceptance tests, and report its real exit code.
   A non-zero exit is a failure: no PR is opened while it fails.
   Run the commands the project's rules list for this stage as well and report their real exit codes; a failing one counts like a failing `check_command`.
3. Drive the real app through every `AC-n` on the surface the user uses, and read the console and network output. For a web UI, do it at 1440x900 and 390x844.
4. Read the diff: nothing outside the spec, no keys or secrets, no unneeded dependency.
5. If the spec is high risk or changes a data structure: check that the previous version of the code still runs against the new data, and write down how to roll back.

On failure go back to step C. The same failure three times: stop, set `blocked` with the evidence, tell the user.

## E. Open the PR

- Delete `product/TEST-LOCK` and commit, so the lock does not travel into main or block the next feature's tests.
- Push `feature/<slug>` and open a PR into main. The user merges.
- PR description: link to the spec; a table of each `AC-n` with its test name and result; build, lint and test results; `check_command` and its exit code when set; evidence (screenshots or output); risk level; rollback; what could not be checked.
- Update STATE.md: stage `build`, status `awaiting merge`, PR number.
- Stop the dev servers, browsers and temporary worktrees you started.
- Report to the user in a few lines and name the next command.

## Not in this stage

No features beyond the spec. No unrelated large refactor. No deleting, skipping or loosening a test to get green.
