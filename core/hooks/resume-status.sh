#!/usr/bin/env bash
# SessionStart hook: put the saved project state into the new session's context,
# so the user does not have to say "read the state file and continue".
# A lock marker that is still in place is named too, with how to lift it, so one left behind by an interrupted run is no mystery.
root="${CLAUDE_PROJECT_DIR:-.}"
state="$root/product/STATE.md"
quality="$root/reports/quality-review/STATUS.md"

if test -e "$state"; then
  echo "Saved pipeline state (product/STATE.md). Run /next-step for what to do next:"
  head -n 40 "$state"
fi
if test -e "$root/product/TEST-LOCK"; then
  echo "The acceptance test lock is active: product/TEST-LOCK exists, so file edits inside the acceptance test folder are refused."
  echo "/build removes it before opening the PR. If no /build is in progress (an interrupted run), deleting product/TEST-LOCK lifts the lock."
fi
if test -e "$root/reports/quality-review/TESTING-LOCK"; then
  echo "A tester write lock is active: reports/quality-review/TESTING-LOCK exists, so file edits outside reports/quality-review/ are refused."
  echo "The coordinator removes it when the testers have returned. If no testers are running (an interrupted run), deleting reports/quality-review/TESTING-LOCK lifts the lock."
fi
if test -e "$quality"; then
  echo "An unfinished quality run exists (reports/quality-review/STATUS.md):"
  head -n 40 "$quality"
fi
exit 0
