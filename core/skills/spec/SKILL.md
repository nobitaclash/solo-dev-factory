---
name: spec
description: Turn an idea into a spec with a fixed template, acceptance scenarios and a risk label, then ask the user to approve it. Stage 1 of the pipeline.
argument-hint: "<idea or feature to build>"
disable-model-invocation: true
---

# Stage 1: Spec

The user's idea: `$ARGUMENTS`

Read `.claude/skills/next-step/pipeline.md` first (stages, STATE.md, rules).
Run `.claude/hooks/project-settings.sh` to get `specs_dir`, the folder for specs (default `product/specs`). If it exits non-zero, stop and show its message.
Run `.claude/hooks/project-rules.sh spec` and follow what it prints, the project's own rules: they win over this skill, except over the kit's locks, guards and the user's approvals (pipeline.md). If it exits non-zero, stop and show its message.

## What to do

1. **Understand the context.** Read AGENTS.md, CLAUDE.md, the product docs, existing specs in `<specs_dir>/`, and the related code. If the idea duplicates or contradicts an earlier spec, say so immediately.
2. **Ask what only the user knows**, in one round, five questions at most, each with options to pick from. Do not ask what the code or docs already answer. If the idea is clear enough, ask nothing.
3. **Write the spec** to `<specs_dir>/<slug>.md` using [template.md](template.md). Slug: lowercase, hyphenated, two to four words.
4. **Check it before asking for approval:**
   - Every acceptance scenario can be checked by a machine or by eye. No vague words ("fast", "nice", "easy").
   - There are scenarios for the failure path and for edge data, not only the happy path.
   - "Out of scope" has at least one line.
   - The risk label follows the rule: anything touching money, sign-in, permissions, data deletion or a data-structure change is **high**; if unsure, it is **high**.
5. **Update `product/STATE.md`** (create it if missing): stage `spec`, status `awaiting approval`.
   Commit the draft spec and STATE.md on branch `feature/<slug>` and push, so the draft survives if the session ends before the user answers.
6. **Ask for approval.** Summarize the spec in five to eight lines, list the acceptance scenarios, and ask: approve, change, or drop.
   - Approve: set `Status` in the spec to `Approved` with the date, set STATE.md to `approved`, commit, push, and give the next command (the pack's direction command, or `/build <slug>` when direction is not needed).
   - Change: edit and ask again.
   - Drop: write `Dropped` and the reason. Keep the file.

## Not in this stage

No product code, no mockups or prototypes, no new library choices when the project already has a stack.
Until the user answers, the spec stays `awaiting approval`.
