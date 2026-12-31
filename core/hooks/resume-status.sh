#!/usr/bin/env bash
# SessionStart hook: put the saved project state into the new session's context,
# so the user does not have to say "read the state file and continue".
# The project settings that differ from the defaults are shown too, as project-settings.sh resolves them.
# When the project keeps its own rules in product/RULES.md, one line names the stages they cover.
# A lock marker that is still in place is named too, with how to lift it, so one left behind by an interrupted run is no mystery.
root="${CLAUDE_PROJECT_DIR:-.}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
state="$root/product/STATE.md"
quality="$root/reports/quality-review/STATUS.md"

if test -e "$state"; then
  echo "Saved pipeline state (product/STATE.md). Run /next-step for what to do next:"
  head -n 40 "$state"
  if settings="$("$here/project-settings.sh" 2>&1)"; then
    changed="$(printf '%s\n' "$settings" | grep -v -x -e 'acceptance_dir: tests/acceptance' -e 'specs_dir: product/specs' -e 'direction_dir: product/direction' -e 'check_command:')"
    if [ -n "$changed" ]; then
      echo "Project settings that differ from the defaults (.claude/hooks/project-settings.sh):"
      printf '%s\n' "$changed"
    fi
  else
    echo "The project settings cannot be used. /spec, /build and the pack's skills stop until product/STATE.md is fixed:"
    printf '%s\n' "$settings"
  fi
fi
if test -e "$root/product/TEST-LOCK"; then
  echo "The acceptance test lock is active: product/TEST-LOCK exists, so file edits inside the acceptance test folder are refused."
  echo "/build removes it before opening the PR. If no /build is in progress (an interrupted run), deleting product/TEST-LOCK lifts the lock."
fi
if test -e "$root/reports/quality-review/TESTING-LOCK"; then
  echo "A tester write lock is active: reports/quality-review/TESTING-LOCK exists, so file edits outside reports/quality-review/ are refused."
  echo "The coordinator removes it when the testers have returned. If no testers are running (an interrupted run), deleting reports/quality-review/TESTING-LOCK lifts the lock (with the web pack installed, .claude/hooks/tester-lock.sh off does the same)."
fi
if test -e "$quality"; then
  echo "An unfinished quality run exists (reports/quality-review/STATUS.md):"
  head -n 40 "$quality"
fi
if test -e "$root/product/RULES.md"; then
  covered=""
  for stage in Always Spec Direction Build Quality Verify; do
    if tr -d '\r' < "$root/product/RULES.md" | grep -q -i -E "^##[[:space:]]*$stage[[:space:]#]*$"; then
      covered="${covered:+$covered, }$stage"
    fi
  done
  echo "Project rules: product/RULES.md covers ${covered:-none of the stages the kit knows}. Each skill reads its part with .claude/hooks/project-rules.sh <stage>."
fi
exit 0
