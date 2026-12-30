---
name: verify-setup
description: Generate this repo's own verification skill (verify-app) - how to launch the app, drive it the way a user would, what evidence to capture, how to clean up - then run it once to prove it works. Run once per project, and again when the way the app runs changes.
argument-hint: "[update, optional: refresh an existing verify-app skill]"
disable-model-invocation: true
---

# Set up the verification skill

Argument: `$ARGUMENTS`

The result is `.claude/skills/verify-app/` in this repo. Its reader is another agent, reading it cold in the middle of a task, having never seen the app.
Write for that reader: real commands, real paths, no placeholders.

If the argument is `update` and the skill exists: read it, rerun step 4, fix what no longer holds, and add new features to the map.

## 1. Learn from the repo; ask the user only what you cannot observe

- **Surface:** what the user touches (a web UI, an API, a CLI, a game window). With several, pick the main one and note the rest.
- **Run:** the dev command the repo documents (package scripts, Makefile, README). Ports, environment variables, seed data, test accounts.
- **Drive:** existing harnesses first (Playwright or Cypress specs, callable endpoints, a debug port). Otherwise a generic recipe: Playwright for web, plain HTTP for services, a PTY or tmux session for a CLI.
- **Observe:** screenshots, response bodies, logs, exit codes, rows in the test database.
- **Isolate:** can two instances run side by side (ports, data folders)? If not, say so in the generated skill.

If the checkout does not build or start, fix that first or report the exact failure and stop. A skill written against a broken base teaches the wrong steps.

## 2. Write `.claude/skills/verify-app/SKILL.md`

Frontmatter with `name: verify-app` and a `description` naming the app, the surface and when to use it. The body has exactly these sections:

- **Launch:** the exact command, and the sign that the app is usable (not merely that a process answers). It must come up from an empty data folder, migrations and seed data included.
- **Doctor:** one read-only check that answers "is this instance worth driving?": right process, right build, the port is ours, the test login is valid.
- **Drive:** the recipe with this repo's real selectors and commands. Select by role and visible label, not by coordinates.
- **Evidence:** what to capture and where it goes. The standard: take the path a user takes, not internal shortcuts; record the action and the state after it; check side effects (rows, files, messages sent) and not only the final screen.
- **Cleanup:** stop what this run started, by process ID, never by name. Cleanup never deletes the evidence.
- **Helpers:** any script the skill ships runs as-is and is shown with an example call.

## 3. Seed the feature map

Create `.claude/skills/verify-app/features/README.md` as an index, plus one file per user-facing feature (start with the top three to five, taken from routes, menus or docs).
Each file answers, from the user's point of view: what the feature is · how to reach it · how to drive it with the chosen harness · what visible end state proves it works · gotchas.
If the seed data lacks what a journey needs, record the journey as failing with the reason. Never weaken a journey to make it pass.

## 4. Prove the skill works

Follow the skill you just wrote, end to end, once: launch, doctor, drive **one** mapped feature, capture evidence, clean up.
After cleanup, confirm the evidence is still where the skill says. Fix what fails and rerun; run cleanup after every failed attempt too.
A skill that has never been run is a draft, not a deliverable.

## 5. Hand over

Commit on a working branch and open a PR. Tell the user: the surface chosen, the launch command, the feature you drove and where its evidence is,
the features mapped but not yet driven, and anything you had to ask about.
