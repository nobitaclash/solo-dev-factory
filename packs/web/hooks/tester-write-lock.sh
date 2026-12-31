#!/usr/bin/env bash
# PreToolUse hook for Edit/Write, registered for the whole project in settings.json (web pack):
# while a tester write lock is active, blocks every write outside reports/quality-review/.
#
# The lock is active when reports/quality-review/TESTING-LOCK exists in the repo that owns the file being written.
# /quality-loop creates that marker before calling the testers and removes it when they have returned (tester-lock.sh on / off).
# The lock is a time window, not a check on who is writing: it applies to every agent in that repo.
python3 -c '
import json, os, sys

try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)

tool_input = data.get("tool_input") or {}
target = tool_input.get("file_path") or tool_input.get("notebook_path")
if not target:
    sys.exit(0)

target_abs = target
if not os.path.isabs(target_abs):
    target_abs = os.path.join(data.get("cwd") or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd(), target_abs)
target_abs = os.path.realpath(target_abs)

# The repo that owns the file: the nearest folder above it that holds the marker.
# Searching upward from the file makes this work the same in the main checkout and in a worktree.
root = None
folder = os.path.dirname(target_abs)
while True:
    if os.path.isfile(os.path.join(folder, "reports", "quality-review", "TESTING-LOCK")):
        root = folder
        break
    parent = os.path.dirname(folder)
    if parent == folder:
        break
    folder = parent
if root is None:
    sys.exit(0)  # no active lock

reports_abs = os.path.realpath(os.path.join(root, "reports", "quality-review"))
if target_abs.startswith(reports_abs + os.sep):
    sys.exit(0)

sys.stderr.write(
    "Blocked: a tester write lock is active, so %s cannot be written. "
    "While testers run they only write under reports/quality-review/; record the problem in your report for the fixing agent. "
    "Only the coordinator lifts the lock, by removing reports/quality-review/TESTING-LOCK when the testers have returned "
    "(/quality-loop step A).\n" % target)
sys.exit(2)
'
