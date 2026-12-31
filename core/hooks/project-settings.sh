#!/usr/bin/env bash
# Prints the resolved settings of the current project, one "name: value" per line:
# acceptance_dir, specs_dir, direction_dir, check_command.
# Not registered as a hook: skills and people run it, so everyone reads the settings the same way.
#
# The settings are the "name: value" lines above the table in product/STATE.md of the project
# ($CLAUDE_PROJECT_DIR, else the current folder). Reading stops at the first table line.
# Defaults: tests/acceptance, product/specs, product/direction, and no check command.
# A folder that is absolute or leaves the repo, or a specs_dir or direction_dir equal to acceptance_dir,
# is refused: the reason goes to stderr, nothing is printed on stdout, and the exit code is 1.
python3 -c '
import os, re, sys

root = os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
values = {"acceptance_dir": "tests/acceptance", "specs_dir": "product/specs",
          "direction_dir": "product/direction", "check_command": ""}
folders = ("acceptance_dir", "specs_dir", "direction_dir")

try:
    with open(os.path.join(root, "product", "STATE.md"), encoding="utf-8-sig", errors="replace") as fh:
        lines = fh.read().splitlines()
except OSError:
    lines = []

seen = set()
for line in lines:
    line = line.strip()
    if line.startswith("|"):
        break  # the table starts here: nothing in or below it is a setting
    m = re.match(r"(%s)\s*:(.*)$" % "|".join(values), line)
    if not m or m.group(1) in seen:
        continue  # the first line for a setting counts, as in protect-acceptance-tests.sh
    name, value = m.group(1), m.group(2).strip()
    seen.add(name)
    if name in folders:
        value = value.strip(chr(96) + chr(34) + chr(39)).strip()
        while len(value) > 1 and value.endswith("/"):
            value = value[:-1]
    if value:
        values[name] = value

errors = []
top = os.path.realpath(root)
real = {}
for name in folders:
    value = values[name]
    real[name] = os.path.realpath(os.path.join(top, value))
    parts = value.replace("\\", "/").split("/")
    if (os.path.isabs(value) or value.startswith(("/", "\\")) or re.match(r"[A-Za-z]:", value) or ".." in parts
            or not (real[name] + os.sep).startswith(top + os.sep)):
        errors.append("%s: %s is refused: the folder must be inside the repo, written as a path relative to its root."
                      % (name, value))
if not errors:
    for name, what in (("specs_dir", "specs"), ("direction_dir", "directions")):
        if real[name] == real["acceptance_dir"]:
            errors.append("%s: %s is refused: %s and acceptance tests cannot share a folder (acceptance_dir is %s)."
                          % (name, values[name], what, values["acceptance_dir"]))
if errors:
    sys.stderr.write("Invalid project settings in product/STATE.md:\n" + "".join("  %s\n" % e for e in errors))
    sys.exit(1)

sys.stdout.reconfigure(newline="\n")
for name in ("acceptance_dir", "specs_dir", "direction_dir", "check_command"):
    print(("%s: %s" % (name, values[name])).rstrip())
'
