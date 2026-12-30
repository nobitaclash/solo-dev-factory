#!/usr/bin/env bash
# PreToolUse hook for Edit/Write, attached to the tester agents:
# testers may only write inside reports/quality-review/.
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

if not os.path.isabs(target):
    target = os.path.join(data.get("cwd") or os.getcwd(), target)
target_abs = os.path.realpath(target)

if "/reports/quality-review/" in target_abs + "/":
    sys.exit(0)

sys.stderr.write(
    "Blocked: testers only write reports inside reports/quality-review/, not %s. "
    "Record the problem in your report for the fixing agent.\n" % target)
sys.exit(2)
'
