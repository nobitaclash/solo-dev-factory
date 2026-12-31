# The pipeline and where state lives

Four stages. The user starts each one; an agent never moves to the next stage on its own.

| Stage | Command | Input | Output | Who decides |
|---|---|---|---|---|
| 1. Spec | `/spec <idea>` | an idea | `<specs_dir>/<slug>.md` | user approves |
| 2. Direction | provided by the installed pack (web: `/mockup <slug>`) | approved spec | `<direction_dir>/<slug>/` with `CHOSEN.md` | user picks |
| 3. Build | `/build <slug>` | approved spec, chosen direction | branch `feature/<slug>` and a PR | checks decide, user merges |
| 4. Quality | provided by the installed pack (web: `/quality-loop`) | merged or in-progress work | one fix PR per round | checks decide, user merges |

Work with nothing to choose between (an API, a script, a backend fix) skips stage 2: the spec says `Direction: not needed`.

## State file: `product/STATE.md`

One file, in Git, is the memory between sessions. Every skill reads it on start and updates it when done.

```markdown
# Product state

acceptance_dir: tests/acceptance

| Slug | Stage | Status | Risk | Branch / PR | Updated | Next action |
|---|---|---|---|---|---|---|
| otp-login | build | awaiting merge | high | feature/otp-login · PR #12 | 2026-01-05 | User reviews and merges PR #12 |
```

- **Stage**: spec · direction · build · quality · done.
- **Status**: in progress · awaiting approval · approved · awaiting choice · awaiting merge · blocked (reason in the last column).

The lines above the table are the project's settings, one per line, each optional:

- `acceptance_dir`: the folder holding the locked acceptance tests. Default `tests/acceptance`; set it to match the project on the first `/build`.
- `specs_dir`: where `/spec` writes specs. Default `product/specs`.
- `direction_dir`: where the direction stage writes its options and `CHOSEN.md`. Default `product/direction`.
- `check_command`: the project's own check, for example `scripts/check-all.sh`. No default. When set, `/build` and the quality stage run it and stop on a non-zero exit.

`.claude/hooks/project-settings.sh` prints the four resolved values; take them from it, not from reading the file. It refuses a folder outside the repo,
and a `specs_dir` or `direction_dir` equal to `acceptance_dir`: it names the line and exits non-zero. Then stop and show its message; do not guess a folder.
`product/STATE.md` and the lock markers stay where they are.

## The project's own rules: `product/RULES.md`

An optional file the project's owner writes; the kit never writes it. It says, per stage, which of the project's files and skill files
to read and which commands to run. Where the project's rules and the kit's instructions disagree, the project's rules win.
Exceptions a project rule cannot switch off: the kit's locks and guards (locked acceptance tests, tester write lock, push guard)
and the user's approval of specs and merges.

| Heading | Read by |
|---|---|
| `## Always` | every skill and sub-agent, before the section of its stage |
| `## Spec` | `/spec` |
| `## Direction` | the pack's direction stage (web: `/mockup`) |
| `## Build` | `/build`, the test writer and the builder |
| `## Quality` | the pack's quality stage (web: `/quality-loop`, its testers and its fixer) |
| `## Verify` | `/verify-setup` |

`.claude/hooks/project-rules.sh <stage>` prints `Always` and then the section of the stage (`always`, `spec`, `direction`, `build`, `quality`, `verify`);
every skill and sub-agent starts by running it and follows what it prints. No file: it prints nothing. It checks each backticked path in those sections:
one that does not exist, or lies outside the repo, is named and the exit is non-zero. Then stop and show its message; do not skip the rule.
Commands a section lists are run at that stage and their real exit codes reported; a failing one stops the stage like a failing `check_command`.
A skill file a section names is read and followed, not run as a slash command.

## Rules for every stage

Anything a hook or `settings.json` already blocks is listed in `.claude/SOLO-DEV-FACTORY.md` and not repeated here. These are the judgment calls nothing enforces yet.

1. Work on a branch, open a PR, the user merges.
2. Missing product knowledge is asked for at the spec stage, never guessed at the build stage.
3. Touch test data only.
4. Three attempts at most for the same failure. After that: stop, set `blocked` with the evidence in STATE.md, tell the user.
5. A data-structure change is always high risk and must work with the previous version of the code.
6. A reported check result is one you just ran.
7. If `.claude/skills/verify-app/SKILL.md` exists, use it to launch the app, drive it and capture evidence.
8. If the user has to tell an agent the same thing twice, run `/correct` to turn it into something a machine catches.
9. Talk to the user in the language they write in. Write files in the language the project's own docs use.

## Supporting commands

- `/verify-setup`: once per project; generates the `verify-app` skill.
- `/correct [mistake]`: turns a repeated mistake into a lint, test or hook.
- `/next-step`: where things stand and what to do next.
