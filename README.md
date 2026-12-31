# solo-dev-factory

**English** · [Tiếng Việt](README.vi.md)

Skills, sub-agents and hooks for [Claude Code](https://code.claude.com) that take a feature from idea to pull request.
Built for one developer: you approve the spec, pick the direction, and merge. The agents do the rest.

It replaces the long prompt you keep retyping with a few short commands, and it replaces "please don't do X" with hooks that stop X.

> **Status: early.** The hooks and the installer are covered by tests (`./tests/run.sh`). `/verify-setup`, `/spec` and `/build` have been run on this repo itself, twice for `/build`; `/mockup` and `/quality-loop` have not yet been run on a real project. Expect rough edges and please report them.

## How it works

```
/spec <idea>  ──►  /mockup <slug>  ──►  /build <slug>  ──►  /quality-loop
   you approve        you pick            you merge the PR     you merge each round's PR
```

| Command | What it does | Where it stops |
|---|---|---|
| `/verify-setup` | Generates a `verify-app` skill for your repo: how to launch the app, drive it like a user, capture evidence, clean up. Runs it once to prove it | Opens a PR |
| `/spec <idea>` | Writes a spec from a fixed template, with numbered acceptance scenarios and a risk label | Waits for your approval |
| `/mockup <slug>` *(web pack)* | Builds two runnable mockups and screenshots them on desktop and mobile | Waits for your choice |
| `/build <slug>` | Writes acceptance tests first and locks them; a separate agent implements against them; the result is verified and a PR is opened | Waits for your merge |
| `/quality-loop [rounds] [scope]` *(web pack)* | Up to five rounds of three independent testers, one fixer, and re-verification | One PR per round |
| `/correct [mistake]` | Turns a mistake agents keep repeating into a lint, test or hook | Opens a PR |
| `/next-step` | Reads the saved state and tells you what to do next, with the exact command | Answers only |

State lives in `product/STATE.md` in your repo, so a new session (or the next day, after your usage limit resets) picks up where the last one stopped: type `/next-step`.

## Install

Requires `bash` and `python3` (on Windows: Git Bash and Python).

```bash
git clone https://github.com/nobitaclash/solo-dev-factory
./solo-dev-factory/install.sh /path/to/your/repo
```

This copies the skills, agents and hooks into `/path/to/your/repo/.claude/` and merges the deny rules and hooks, the core's and the pack's, into your existing `.claude/settings.json` without removing anything of yours. Run it again to update.

If your repo has an `AGENTS.md` at its root, the installer also adds one short block to the end of it, between two `solo-dev-factory` marker comments. The block tells agents that read `AGENTS.md` what the pipeline is, where its state lives and which skill file to open for each job. Everything outside the markers stays byte for byte as it was; running the installer again replaces the block where it stands, so write your own text outside the markers. A repo without `AGENTS.md` is not given one, and an `AGENTS.md` that is a symlink or has damaged markers is left alone; the output says so.

Options: `--pack web` (default) or `--pack none` for the core only. `--dry-run` prints what the install would add, replace and merge, including what would happen to the block in `AGENTS.md`, and changes nothing; use it first on a repo that already has a `.claude/` folder.

Then commit `.claude/`, open Claude Code at the root of your repo, and run:

```
/verify-setup
```

### Uninstall

```bash
./solo-dev-factory/install.sh --uninstall --dry-run /path/to/your/repo   # prints what would be removed and kept, changes nothing
./solo-dev-factory/install.sh --uninstall /path/to/your/repo
```

Every install writes `.claude/solo-dev-factory.manifest.json` in your repo: the files it copied, each with a checksum, the deny rules and hooks it added to `settings.json` (only the ones you did not already have), and the block it wrote to `AGENTS.md`, if any. `--uninstall` removes exactly what that manifest lists, then the folders left empty, then the manifest, and prints each thing it removed.

- A file you changed after installing is kept, and named in the output as modified.
- The block in `AGENTS.md` is removed together with the blank line the installer put before it, which leaves the file as it was before the install. If you changed the text between the markers, the block is kept and named as changed. A manifest written before the block existed does not record one, and `AGENTS.md` is then left alone; delete the two marker lines and what is between them by hand.
- Your own skills, agents, hooks and settings entries are not touched, including a deny rule you already had that happens to match one of ours.
- What the pipeline generated while you used it stays: `product/`, `reports/`, the `verify-app` skill, rows in `CLAUDE.md`.
- Without a manifest, `--uninstall` stops and changes nothing.

**Repos installed before uninstall existed** have no manifest. Run the installer there once more to create one, then uninstall. That manifest can only record the settings entries added on that run, so the deny rules and hooks the older install put in `settings.json` are treated as yours and stay; remove those by hand.

## Using it on an existing project

1. Install, then run `/verify-setup` once. On an old project this is the most useful first step: it also shows you immediately if the app no longer builds or starts.
2. To review and fix what is already there: `/quality-loop 1` for a first round, then look at the PR.
3. For new features only: `/spec` → `/mockup` → `/build`. Existing features do not need specs written after the fact.
4. Small fixes: just chat as usual. The hooks still apply.

### Using a project's own folders

By default specs go to `product/specs/`, chosen directions to `product/direction/` and acceptance tests to `tests/acceptance/`. A project that already has its own places says so in `product/STATE.md`, above the table, one setting per line, each optional:

```
acceptance_dir: test/e2e
specs_dir: docs/plans
direction_dir: docs/design
check_command: scripts/check-all.sh
```

| Line | What it does | Default |
|---|---|---|
| `acceptance_dir` | The folder of the acceptance tests, locked during `/build` | `tests/acceptance` |
| `specs_dir` | Where `/spec` writes specs and `/mockup` and `/build` read them | `product/specs` |
| `direction_dir` | Where `/mockup` writes its options and `CHOSEN.md`, and `/build` reads them | `product/direction` |
| `check_command` | The project's own check. `/build` runs it when verifying, in addition to the acceptance tests, and opens no PR while it fails; `/quality-loop` runs it after each fixing round | none |

`.claude/hooks/project-settings.sh` prints the four resolved values; the skills read them from it, and the session-start output names the ones that differ from the defaults. A folder outside the repo, or a `specs_dir` or `direction_dir` equal to `acceptance_dir`, is refused: the script names the line and exits non-zero, and the skills stop.

`product/STATE.md` and the lock markers stay where they are. The settings are written by hand, the kit's spec template and `<slug>.md` names are used inside the folder you choose, and specs that already exist are not moved when a setting changes.

### Using a project's own rules and skills

A project with history has its own rules for what the output must look like: an `AGENTS.md`, a design reference, an acceptance gate, its own checks and skills. Name them in one file, `product/RULES.md`, under up to six fixed headings. You write it, in your own words (or ask an agent to); the installer never touches it. An example for a project that has all of the above:

```markdown
# Project rules

## Always

- Read `AGENTS.md` first: code rules, mandatory tests, and what needs the owner's consent.

## Direction

- Design from `docs/design/design-reference.md` and the screen patterns in `.ai/patterns/*.md`.
- Read and follow the project's own skill, `.agents/skills/impeccable/SKILL.md`.

## Build

- Run `pnpm ui:verify` before opening the PR.

## Quality

- Judge every screen against `.ai/UI_ACCEPTANCE_GATE.md` and `docs/design/design-reference.md`, and cite them in the report.
- Run `pnpm ui:verify` after each fixing round.
```

| Heading | Who reads it |
|---|---|
| `## Always` | every skill and sub-agent, before the section of its stage |
| `## Spec` | `/spec` |
| `## Direction` | `/mockup` |
| `## Build` | `/build`, the test writer and the builder |
| `## Quality` | `/quality-loop`, its three testers and its fixer |
| `## Verify` | `/verify-setup` |

Every skill and sub-agent starts by running `.claude/hooks/project-rules.sh <stage>` (`always`, `spec`, `direction`, `build`, `quality` or `verify`), which prints `Always` and then the section of that stage, and follows what it prints. So the rules also reach sub-agents that start with a fresh context. Any other heading (`## Notes`) is yours and is never printed. The session-start output names the stages the file covers. Without the file nothing changes.

- **Paths are checked.** Anything in backticks that looks like a path in the repo (it has a slash or a file extension) must exist. A rule that points at a moved file, or outside the repo, makes the script name the path and its section and exit non-zero, and the skill stops instead of silently skipping the rule. Commands with arguments, URLs, globs (`.ai/patterns/*.md`), `<placeholders>` and single words (`main`, `pnpm`) are not checked. Write a slash command or a branch name without backticks, or it is taken for a path.
- **Commands are run.** A command a section lists is run at that stage and its real exit code reported; a failing one stops the stage like a failing `check_command`.
- **Skills are read, not run.** A section can tell the agent to read and follow a skill file; it cannot run it as a slash command or replace a stage of the kit.
- **Who wins.** Where the project's rules and the kit's instructions disagree, the project's rules win. A project rule cannot switch off the kit's locks and guards (locked acceptance tests, tester write lock, push guard) or your approval of specs and merges.

The kit delivers the rules to the right stage and checks the paths; it does not parse or enforce what the files say.

## What a machine enforces

The idea, borrowed from Lauren Tan's pstack: an instruction costs nothing to ignore, so anything that can be a check should be a check.

| Rule | Enforced by | Reach |
|---|---|---|
| No push to main/master, no force push | `block-main-push.sh` | Every agent `git push` |
| Nobody edits the acceptance tests while they are locked | `protect-acceptance-tests.sh`, active while `product/TEST-LOCK` exists | File-editing tools, every agent. Shell edits are caught by `git diff` and `git status` checks against the lock commit during `/build` |
| Nobody edits outside `reports/quality-review/` while testers run, so testers cannot edit source | `tester-write-lock.sh` *(web pack)*, active while `reports/quality-review/TESTING-LOCK` exists | File-editing tools, every agent. `/quality-loop` switches the marker with `.claude/hooks/tester-lock.sh on <round>` before calling the testers and `.claude/hooks/tester-lock.sh off` when they have returned |
| No recursive delete, `git reset --hard`, `git clean`, `sudo` | deny rules in `settings.json` | Every agent |
| No reading or editing `.env` files | deny rules in `settings.json` | Every agent |
| A new session knows the saved state, the project settings that differ from the defaults, the stages `product/RULES.md` covers, and any lock still on | `resume-status.sh` | Loaded at session start |

**Known limits.** The test lock and the tester lock cover the file tools, not shell commands: a tester can still change a file with `sed` or a redirect. The tester lock is a time window, not a check on who is writing: while its marker exists it stops every agent in the repo, and a marker left behind by an interrupted run keeps blocking edits until you lift it with `.claude/hooks/tester-lock.sh off` or delete it (the session-start output names it). The testers' working files (scripts, data, screenshots) go under `reports/quality-review/round-NN/work/`, which Git ignores, so a commit of a round holds only the reports and the screenshots stay on the machine that ran the round; a linter that does not follow Git's ignore rules still sees those files and must exclude `reports/` itself. All hooks are registered in `settings.json`, and that kind has been seen blocking real tool calls; a hook declared in an agent's own file did not fire in the one session where it was probed, so none is declared that way. Deny rules are pattern matches, not a sandbox. Give agents test keys and a test database; no prompt or hook is a substitute for that.

If you prefer agents to push straight to main, remove the `block-main-push.sh` entry from `.claude/settings.json` in your repo.

## Layout

```
core/         works for any kind of project
  skills/     spec, build, correct, next-step, verify-setup
  agents/     acceptance-test-writer, feature-builder
  hooks/      block-main-push, protect-acceptance-tests, resume-status,
              project-settings (not a hook: prints a project's folders and check command),
              project-rules (not a hook: prints a project's own rules for one stage)
  settings.json
packs/web/    the stages that depend on the kind of product
  skills/     mockup, quality-loop
  agents/     desktop-reviewer, mobile-reviewer, functional-qa, quality-fixer
  hooks/      tester-write-lock,
              tester-lock (not a hook: switches the tester write lock on and off, and keeps testers' working files out of Git)
  settings.json  the pack's own hook registration, merged like the core one
install.sh    copies core + one pack into a repo's .claude/ and adds a pointer block to its AGENTS.md, if it has one; --uninstall removes them again
tests/run.sh  tests for the hooks and the installer
tests/acceptance/  locked acceptance tests, one script per spec
```

### Adding a pack

A pack supplies the two stages the core leaves open:

- **Direction** (stage 2): a skill that produces options for the user to choose from and writes `<direction_dir>/<slug>/CHOSEN.md` (default `product/direction`; the folder comes from `.claude/hooks/project-settings.sh`).
- **Quality** (stage 4): a skill that tests the product the way its users experience it and opens fix PRs.

Create `packs/<name>/` with `skills/`, `agents/`, optional `hooks/`, and a `PACK.md`. A pack that needs a hook registered or a deny rule ships its own `settings.json` in the same shape as `core/settings.json`; the installer merges it into the target's `settings.json` only when that pack is installed, and `--uninstall` removes it again. A game pack, for example, would replace mockups with a playable prototype and the responsive testers with play-testers. Pull requests welcome.

## Using Claude Code subscriptions

Every stage here is started by you, in an ordinary Claude Code session. Nothing in this repo runs agents on a timer or from a script. If you build unattended automation on top of it, read Anthropic's terms for your plan first; API keys are the supported route for that.

## Development

```bash
./tests/run.sh
```

## Credits

- The skill, sub-agent and hook layout follows [Claude Code Game Studios](https://github.com/Donchitos/Claude-Code-Game-Studios).
- "Checks before instructions", the per-app verification skill, and `/correct` come from Lauren Tan's [pstack](https://github.com/cursor/plugins/tree/main/pstack) (MIT). The text here is rewritten, not copied.

Not affiliated with or endorsed by Anthropic.

## License

[MIT](LICENSE)
