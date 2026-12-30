#!/usr/bin/env bash
# PreToolUse hook for Bash: blocks agent pushes to main/master and force pushes.
# The user merges through a pull request.
# Only real "git ... push" segments are inspected, not the rest of the command line.
python3 -c '
import json, re, subprocess, sys

try:
    cmd = json.load(sys.stdin).get("tool_input", {}).get("command", "")
except Exception:
    sys.exit(0)

def deny(msg):
    sys.stderr.write(msg + "\n")
    sys.exit(2)

for seg in re.split(r"&&|\|\||[;|\n]", cmd):
    words = seg.split()
    if len(words) < 2 or words[0] != "git" or "push" not in words[1:]:
        continue
    args = words[words.index("push") + 1:]
    if any(a in ("-f", "--force") or a.startswith("--force-with-lease") or a.startswith("+") for a in args):
        deny("Blocked: no force push. Push normally to your working branch.")
    refs = [a for a in args if not a.startswith("-")][1:]
    if any(r.split(":")[-1] in ("main", "master") for r in refs):
        deny("Blocked: no push to main. Push your working branch and open a PR for the user to merge.")
    if not refs:
        try:
            branch = subprocess.run(["git", "symbolic-ref", "--short", "HEAD"],
                                    capture_output=True, text=True).stdout.strip()
        except Exception:
            branch = ""
        if branch in ("main", "master"):
            deny("Blocked: you are on %s. Create a working branch, push that, and open a PR." % branch)
sys.exit(0)
'
