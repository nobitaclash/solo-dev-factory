# solo-dev-factory, installed in this repo

Skills, sub-agents and hooks for Claude Code that take a feature from idea to pull request.
You approve the spec, pick the direction, and merge. Source: https://github.com/nobitaclash/solo-dev-factory

## Commands

| Command | What it does | Where it stops |
|---|---|---|
| `/verify-setup` | Generates the `verify-app` skill: launch, drive, evidence, cleanup. Runs it once to prove it | Opens a PR |
| `/spec <idea>` | Writes a spec with acceptance scenarios and a risk label | Waits for your approval |
| `/build <slug>` | Acceptance tests first and locked, then implementation, verification, PR | Waits for your merge |
| `/correct [mistake]` | Turns a repeated agent mistake into a lint, test or hook | Opens a PR |
| `/next-step` | Reads the state and names the next action with its command | Answers only |

Packs add the direction and quality stages. The web pack adds `/mockup <slug>` and `/quality-loop [rounds] [scope]`.

State lives in `product/STATE.md`, specs in `product/specs/`, chosen directions in `product/direction/`.

## What a machine enforces

Rules listed here are not repeated in the skills. `/correct` keeps a similar table in this repo's `CLAUDE.md`.

| Rule | Enforced by | Reach |
|---|---|---|
| No push to main/master, no force push | `hooks/block-main-push.sh` | Every agent `git push` |
| Nobody edits acceptance tests while they are locked | `hooks/protect-acceptance-tests.sh`, active while `product/TEST-LOCK` exists | File-editing tools, every agent. Shell edits are caught by the `git diff` and `git status` checks against the lock commit in `/build` |
| No recursive delete, `git reset --hard`, `git clean`, `sudo` | `settings.json` deny rules | Every agent |
| No reading or editing `.env` files | `settings.json` deny rules | Every agent |
| A new session knows the saved state | `hooks/resume-status.sh` | Loads `product/STATE.md` at session start |

The hooks need `bash` and `python3`.
