# <Feature name>

- **Slug:** <slug>
- **Status:** Awaiting approval
- **Risk:** low | medium | high (one-line reason)
- **Direction:** needed | not needed

## Problem

Who runs into what, and how they cope today. Two to four sentences.

## What it does

The behavior the user will see, in the order they meet it. No implementation detail.

## Out of scope

Things a reader could assume are included but are not, this time.

## Biggest assumption

The one thing that, if wrong, makes the feature pointless, and the earliest way to test it.

## Acceptance scenarios

One ID per scenario, used all the way to the tests. This is the contract: acceptance tests follow these IDs.

| ID | Situation | Action | Result that must be visible |
|---|---|---|---|
| AC-1 | | | |
| AC-2 | (failure path) | | |
| AC-3 | (edge data: empty, very long, duplicate) | | |

## Data and compatibility

Any new or changed table, column or stored format. If so: does the previous version of the code still run against the new data, and how is the change rolled back.

## Cost and dependencies

External services, new libraries, monthly running cost. Write "none" if there are none.

## Open questions

Points the user has not decided. A spec with an open question that affects an acceptance scenario is not ready for approval.
