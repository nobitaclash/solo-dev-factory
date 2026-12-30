#!/usr/bin/env bash
# SessionStart hook: put the saved project state into the new session's context,
# so the user does not have to say "read the state file and continue".
root="${CLAUDE_PROJECT_DIR:-.}"
state="$root/product/STATE.md"
quality="$root/reports/quality-review/STATUS.md"

if test -e "$state"; then
  echo "Saved pipeline state (product/STATE.md). Run /next-step for what to do next:"
  head -n 40 "$state"
fi
if test -e "$quality"; then
  echo "An unfinished quality run exists (reports/quality-review/STATUS.md):"
  head -n 40 "$quality"
fi
exit 0
