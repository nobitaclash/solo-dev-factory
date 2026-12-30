---
name: mockup
description: Build two runnable mockups for an approved spec, screenshot them on desktop and mobile, and let the user pick one. Stage 2 (direction) of the pipeline, web pack.
argument-hint: "<spec slug>"
disable-model-invocation: true
---

# Stage 2: Mockup

Spec to mock up: `$ARGUMENTS`

Read `.claude/skills/next-step/pipeline.md` first (stages, STATE.md, rules).

## Entry conditions

- `product/specs/<slug>.md` has `Status: Approved`. If not, stop and point the user to `/spec`.
- If the spec says `Direction: not needed`, stop and point to `/build <slug>`.

## What to do

1. **Read** the spec, the design system, and the two or three existing screens closest to this feature, to stay consistent.
2. **Build exactly two options** that differ in approach, not just in color:
   one page versus several steps, a table versus cards, inline editing versus a dialog.
   Write one sentence per option: what it trades for what.
3. **The mockups must run** and be clickable through the main acceptance scenarios, on fake data.
   - The project already has a UI: build with its own components and design system, on a preview route or page, wired to no real data.
   - The project has nothing yet: one self-contained HTML file per option.
   - Save them in `product/direction/<slug>/option-a/` and `option-b/`.
4. **Show every state** the spec mentions: empty, loading, error, success, long content.
5. **Screenshot in a real browser** at 1440x900 and 390x844 for each option, saved in the same folder.
   Look at the screenshots yourself: fix broken layout, horizontal overflow or clipped text before showing the user.
6. **Update `product/STATE.md`**: stage `direction`, status `awaiting choice`. Commit on `feature/<slug>` and push.
7. **Let the user choose.** Send the screenshots of both, name the main difference, and ask: A, B, or a mix (what from which).
   - Once chosen: write `product/direction/<slug>/CHOSEN.md` (option, date, adjustments the user asked for),
     set STATE.md to `approved`, commit, and give the next command, `/build <slug>`.
   - If the choice changes an acceptance scenario: edit the spec and say which scenario changed.

## Not in this stage

No real logic, no real API calls, no database tables. Do not choose for the user.
A mockup exists to pick a direction; its code is not automatically kept at the build stage.
