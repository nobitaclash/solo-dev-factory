#!/usr/bin/env bash
# Prints the project's own rules for one stage: project-rules.sh <stage>
# with <stage> one of always, spec, direction, build, quality, verify.
# Not registered as a hook: skills, sub-agents and people run it, so everyone gets the same rules at the same stage.
#
# The rules are product/RULES.md of the project ($CLAUDE_PROJECT_DIR, else the current folder), written by the
# project's owner under the headings "## Always", "## Spec", "## Direction", "## Build", "## Quality", "## Verify".
# The script prints the Always section, then the section of the stage. Any other "## " heading is never printed.
# No file: exit 0 and no output.
#
# Before printing, every item in backticks in those sections that looks like a repo path (it has a slash or ends
# in a known file extension; no spaces, not a URL, no glob character, no <placeholder>) is checked.
# A path that is absolute or leaves the repo, or that does not exist, is refused: the reason goes to stderr,
# nothing is printed on stdout, and the exit code is 1. An unknown stage exits 2.
python3 -c '
import os, re, sys

STAGES = ("always", "spec", "direction", "build", "quality", "verify")
EXTENSIONS = ("md mdx txt json yaml yml toml ini cfg lock sh py js jsx mjs cjs ts tsx css scss html xml sql csv "
              "rb go rs java kt swift php vue svelte png jpg svg pdf").split()

stage = sys.argv[1].lower() if len(sys.argv) == 2 else ""
if stage not in STAGES:
    sys.stderr.write("project-rules.sh: %s. Usage: project-rules.sh <stage>, with <stage> one of: %s.\n"
                     % ("unknown stage \"%s\"" % sys.argv[1] if len(sys.argv) == 2 else "one stage is expected",
                        ", ".join(STAGES)))
    sys.exit(2)

root = os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
try:
    with open(os.path.join(root, "product", "RULES.md"), encoding="utf-8-sig", errors="replace") as fh:
        lines = fh.read().splitlines()
except OSError:
    sys.exit(0)  # no rules file: the project has no rules of its own

# Every "## " heading starts a section; only the six known names are kept.
sections = {}
current = None
for line in lines:
    m = re.match(r"##(?!#)\s*(.*?)[\s#]*$", line)
    if m:
        current = m.group(1).strip().lower()
        current = current if current in STAGES else None
    if current:
        sections.setdefault(current, []).append(line.rstrip())

wanted = [name for name in dict.fromkeys(("always", stage)) if name in sections]

errors = []
top = os.path.realpath(root)
tick = chr(96)
for name in wanted:
    for item in re.findall("%s([^%s]+)%s" % (tick, tick, tick), "\n".join(sections[name][1:])):
        item = item.strip()
        if (not item or re.search(r"\s|[*?\[<>]|://", item)
                or not ("/" in item or "\\" in item or item.rsplit(".", 1)[-1].lower() in EXTENSIONS and "." in item)):
            continue  # a word, a command with arguments, a URL, a glob or a placeholder: not a path
        parts = item.replace("\\", "/").split("/")
        real = os.path.realpath(os.path.join(top, item))
        if (os.path.isabs(item) or item.startswith(("/", "\\")) or re.match(r"[A-Za-z]:", item) or ".." in parts
                or not (real + os.sep).startswith(top + os.sep)):
            errors.append("%s: %s is refused: a path must be inside the repo, written relative to its root."
                          % (name.capitalize(), item))
        elif not os.path.exists(real):
            errors.append("%s: %s does not exist in the repo." % (name.capitalize(), item))
if errors:
    sys.stderr.write("Invalid project rules in product/RULES.md (section: path):\n" + "".join("  %s\n" % e for e in errors)
                     + "Fix the path or the rule, then run this again.\n")
    sys.exit(1)

sys.stdout.reconfigure(newline="\n")
blocks = []
for name in wanted:
    body = sections[name]
    while body and not body[-1]:
        body = body[:-1]
    blocks.append("\n".join(body))
if blocks:
    print("\n\n".join(blocks))
' "$@"
