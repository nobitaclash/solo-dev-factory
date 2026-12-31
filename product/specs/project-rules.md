# Follow a project's own rules and skills at each stage

- **Slug:** project-rules
- **Status:** Approved (2026-12-31)
- **Risk:** medium (changes what every skill and sub-agent reads before acting; a wrong precedence rule could let the kit override a project's rule, or the reverse for a lock)
- **Direction:** not needed

## Problem

A project with history has its own rules and skills for what the output must look like. FloraMax has `AGENTS.md` (code rules, mandatory tests, what needs the Owner's consent), a design kit (`docs/design/design-reference.md`, screen patterns in `.ai/patterns/`, the acceptance gate `.ai/UI_ACCEPTANCE_GATE.md`, UI contracts checked by `pnpm ui:verify`), and its own skill `.agents/skills/impeccable/`. The kit's skills know none of this: `/mockup` would design a screen without the project's patterns, the three testers of `/quality-loop` would judge a page without the acceptance gate, `/build` would not run `ui:verify`. After `project-paths` the kit uses the project's folders and check command, but there is still no place to say "at this stage, also read these files and run these commands", and no rule for which side wins when they disagree. Today it depends on the agent happening to read `AGENTS.md`.

## What it does

1. A project may keep one file, `product/RULES.md`, the project's adapter for the kit. It has up to six sections with fixed headings: `## Always`, `## Spec`, `## Direction`, `## Build`, `## Quality`, `## Verify`. Each section lists, in the owner's own words, the files and skills to read and the commands to run at that stage.
2. A script shipped with the core, `.claude/hooks/project-rules.sh <stage>`, prints the `Always` section followed by the section of the given stage. It checks every path named in backticks in those sections: a path that does not exist in the repo is reported by name and the script exits non-zero, so a rule that points at a moved file is caught before work starts instead of being silently skipped.
3. Every skill of the kit starts by running the script for its stage and follows what it prints. Every sub-agent the kit ships (test writer, builder, the three testers, the fixer) does the same for its stage, so the rules reach agents that start with a fresh context.
4. One precedence rule, stated in the pipeline guide and in each skill: where the project's rules and the kit's instructions disagree, the project's rules win. Exceptions: the kit's locks and guards (locked acceptance tests, tester write lock, push guard) and the rule that the user approves specs and merges; a project rule cannot switch these off.
5. Commands listed under a stage are run at that stage and their real exit codes reported; a failing one stops the stage like a failing `check_command`.
6. At session start, the state summary says that `product/RULES.md` exists and names the stages it covers.
7. Without `product/RULES.md` everything behaves as today.

## Out of scope

- Writing `product/RULES.md` for a project automatically; the README gives a worked example and the owner (or an agent, when asked) writes it.
- Parsing or enforcing the content of the project's rules; the kit only delivers them to the right stage and checks that the named paths exist.
- Running a project's own skills as slash commands; a section can only tell the agent to read and follow a skill file.
- Replacing a kit stage by a project's own process (for example swapping `/mockup` for the project's mockup gate entirely).
- Resolving conflicts between two of the project's own rule files.

## Biggest assumption

That delivering the right files at the right stage is enough for an agent to follow them, without the kit understanding their content. Earliest test: write `product/RULES.md` for FloraMax, run the three testers of `/quality-loop` on one screen, and check that their reports cite `.ai/UI_ACCEPTANCE_GATE.md` and the design reference.

## Acceptance scenarios

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | Installed repo with no `product/RULES.md` | `.claude/hooks/project-rules.sh build` | Exit 0 and no output |
| AC-2 | `RULES.md` with `## Always` (names `AGENTS.md`) and `## Build` (names `docs/code-rules.md` and the command `pnpm ui:verify final`), both files present | `project-rules.sh build` | Exit 0; the output contains the text of both sections, `Always` first; it does not contain the text of `## Quality` |
| AC-3 | Same file | `project-rules.sh quality` and `project-rules.sh spec` | `quality` prints `Always` + `Quality`; `spec`, which has no section, prints `Always` only |
| AC-4 | (failure path) `## Build` names `docs/moved.md`, which does not exist | `project-rules.sh build` | Exit non-zero; the message names `docs/moved.md` and the section `Build`; `project-rules.sh spec` on the same file still exits 0 |
| AC-5 | (failure path) An unknown stage | `project-rules.sh deploy` | Exit non-zero; the message lists the six valid stages |
| AC-6 | (edge) Headings in another case (`## build`), CRLF line endings, a heading the kit does not know (`## Notes`), a backticked command with arguments (`` `pnpm ui:verify final <contract>` ``), a backticked URL, a backticked glob (`.ai/patterns/*.md`) | `project-rules.sh build` | The section is found; `Notes` is never printed; the command, URL and glob are not treated as missing paths; exit 0 |
| AC-7 | (edge) A path that leaves the repo (`../secrets.md`) or is absolute | `project-rules.sh always` | Exit non-zero; the message names the path and says it must be inside the repo |
| AC-8 | `RULES.md` with `Always` and `Quality` | Run the session-start hook | The output says `product/RULES.md` is present and names `Always` and `Quality`; without the file it says nothing about rules |
| AC-9 | The installed skills `/spec`, `/build`, `/verify-setup`, `/next-step`, `/mockup`, `/quality-loop` and the installed agents (test writer, builder, three testers, fixer) | Read their text | Each names `project-rules.sh` with its own stage; the pipeline guide states the precedence rule and its exceptions (locks, guards, user approval) |
| AC-10 | `./install.sh <repo> --pack none`, then `--uninstall` | Check the script | Installed and executable after install; removed by uninstall; a user's `product/RULES.md` is untouched by install, reinstall and uninstall |
| AC-11 | (live) FloraMax with a `product/RULES.md` naming its acceptance gate and design reference under `Quality` | A tester sub-agent of the kit reviews one screen | Its report cites the gate or the design reference by file name; recorded in the PR |

## Data and compatibility

One new optional file, `product/RULES.md`, owned by the project and never written by the installer. Projects without it behave as before. An older kit version ignores the file. Rollback: revert the commit; the file can stay.

## Cost and dependencies

None.

## Open questions

None.
