#!/usr/bin/env bash
# PreToolUse hook for Edit/Write, attached to the feature-builder agent:
# blocks writes into the locked acceptance test folder.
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

root = os.path.realpath(os.environ.get("CLAUDE_PROJECT_DIR") or data.get("cwd") or os.getcwd())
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
if not os.path.isabs(target):
    target = os.path.join(data.get("cwd") or root, target)
target_abs = os.path.realpath(target)

# In a worktree the locked folder sits at the same relative path under the worktree root.
rel_hit = ("/" + locked.strip("/") + "/") in (target_abs + "/")

if target_abs == locked_abs or target_abs.startswith(locked_abs + os.sep) or rel_hit:
    sys.stderr.write(
        "Blocked: %s is inside the locked acceptance test folder (%s). "
        "If a test contradicts the spec, stop and report it to the coordinator.\n" % (target, locked))
    sys.exit(2)
sys.exit(0)
'
