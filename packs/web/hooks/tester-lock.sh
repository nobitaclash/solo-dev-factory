#!/usr/bin/env bash
# Not a hook: switches the tester write lock of a project on and off (web pack). /quality-loop step A calls it.
#   tester-lock.sh on <round>   create reports/quality-review/round-NN/work/, make sure reports/quality-review/.gitignore
#                               ignores the working files and the marker, then create the marker TESTING-LOCK
#   tester-lock.sh off          remove the marker; nothing else is deleted
#   tester-lock.sh status       say whether the lock is on and for which round
# The project is $CLAUDE_PROJECT_DIR, else the current folder. While the marker exists, tester-write-lock.sh
# refuses every file edit outside reports/quality-review/.
set -eu

root="${CLAUDE_PROJECT_DIR:-$PWD}"
reports_rel="reports/quality-review"
reports="$root/$reports_rel"
marker="$reports/TESTING-LOCK"
ignore="$reports/.gitignore"

usage() {
  {
    echo "Usage: tester-lock.sh on <round> | off | status"
    echo "  <round> is a positive whole number: 3 and 03 both mean round-03."
  } >&2
  exit 64
}

locked_round() { # the round the marker names, as its first line says it
  local first=""
  IFS= read -r first < "$marker" || true
  printf '%s' "${first:-an unnamed round}"
}

case "${1:-}" in
  on)
    [ "$#" = 2 ] || usage
    round="$2"
    case "$round" in ''|*[!0-9]*) usage ;; esac
    while [ "${round#0}" != "$round" ]; do round="${round#0}"; done
    [ -n "$round" ] || usage
    [ "${#round}" -ge 2 ] || round="0$round"
    if [ -e "$marker" ]; then
      echo "The tester write lock is already on for $(locked_round) ($reports_rel/TESTING-LOCK); nothing was changed. Lift it first with: .claude/hooks/tester-lock.sh off" >&2
      exit 1
    fi
    mkdir -p "$reports/round-$round/work"
    for line in 'round-*/work/' 'TESTING-LOCK'; do
      if [ ! -e "$ignore" ]; then
        echo "# Testers' working files and the lock marker stay out of Git (.claude/hooks/tester-lock.sh)." > "$ignore"
      fi
      if ! grep -q -x -F -- "$line" "$ignore"; then
        # An owner's file may end without a newline: finish its last line before adding one.
        if [ -s "$ignore" ] && [ -n "$(tail -c 1 "$ignore")" ]; then echo >> "$ignore"; fi
        echo "$line" >> "$ignore"
      fi
    done
    echo "round-$round" > "$marker"
    echo "The tester write lock is on for round-$round: file edits outside $reports_rel/ are refused; working files go under $reports_rel/round-$round/work/."
    ;;
  off)
    [ "$#" = 1 ] || usage
    if [ -e "$marker" ]; then
      rm "$marker"
      echo "The tester write lock has been lifted: $reports_rel/TESTING-LOCK removed."
    else
      echo "The tester write lock was not on; nothing was removed."
    fi
    ;;
  status)
    [ "$#" = 1 ] || usage
    if [ -e "$marker" ]; then
      echo "The tester write lock is on for $(locked_round) ($reports_rel/TESTING-LOCK exists)."
    else
      echo "The tester write lock is off."
    fi
    ;;
  *) usage ;;
esac
