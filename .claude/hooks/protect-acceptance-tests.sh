#!/usr/bin/env bash
# PreToolUse hook for Edit/Write, registered for the whole project in settings.json:
# while a test lock is active, blocks every write into the locked acceptance test folder.
#
# The lock is active when product/TEST-LOCK exists in the repo that owns the file being written.
# /build creates that marker after committing the acceptance tests and removes it before opening the PR.
# The folder comes from the "acceptance_dir:" line in product/STATE.md; default tests/acceptance.
python3 -c '
import json, os, re, sys

try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)

tool_input = data.get("tool_input") or {}
target = tool_input.get("file_path") or tool_input.get("notebook_path")
if not target:
    sys.exit(0)

if not os.path.isabs(target):
    target = os.path.join(data.get("cwd") or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd(), target)
target_abs = os.path.realpath(target)

# The repo that owns the file: the nearest folder above it that holds product/TEST-LOCK.
# Searching upward from the file makes this work the same in the main checkout and in a worktree.
root = None
folder = os.path.dirname(target_abs)
while True:
    if os.path.isfile(os.path.join(folder, "product", "TEST-LOCK")):
        root = folder
        break
    parent = os.path.dirname(folder)
    if parent == folder:
        break
    folder = parent
if root is None:
    sys.exit(0)  # no active lock

locked = "tests/acceptance"
try:
    with open(os.path.join(root, "product", "STATE.md"), encoding="utf-8") as fh:
        for line in fh:
            m = re.match(r"\s*acceptance_dir:\s*(\S+)", line)
            if m:
                locked = m.group(1).strip(chr(96) + chr(34) + chr(39))
                break
except OSError:
    pass

locked_abs = os.path.realpath(os.path.join(root, locked))
if target_abs == locked_abs or target_abs.startswith(locked_abs + os.sep):
    sys.stderr.write(
        "Blocked: %s is inside the locked acceptance test folder (%s). "
        "If a test contradicts the spec, stop and report it to the coordinator. "
        "Only the coordinator lifts the lock, by removing product/TEST-LOCK as described in /build step C.\n"
        % (target, locked))
    sys.exit(2)
sys.exit(0)
'
