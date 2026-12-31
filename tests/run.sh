#!/usr/bin/env bash
# Tests for the hooks and the installer. Run from anywhere: ./tests/run.sh
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
fail=0

check() { # check <description> <expected exit code> <actual exit code>
  if [ "$2" = "$3" ]; then
    echo "  ok    $1"
  else
    echo "  FAIL  $1 (expected exit $2, got $3)"
    fail=1
  fi
}

payload() { # payload <key> <value> [cwd]
  python3 -c 'import json,sys; print(json.dumps({"tool_input": {sys.argv[1]: sys.argv[2]}, "cwd": sys.argv[3]}))' "$1" "$2" "${3:-$work}"
}

push_case() { # push_case <expected> <command>
  payload command "$2" | "$root/core/hooks/block-main-push.sh" 2>/dev/null
  check "push guard: $2" "$1" "$?"
}

echo "block-main-push.sh"
mkdir -p "$work/repo" && git -C "$work/repo" init -q -b work-branch
cd "$work/repo"
push_case 0 "git push -u origin feature/otp-login"
push_case 0 "git push origin fix-main-menu"
push_case 0 "ls -la"
push_case 0 "test -f a && git push origin quality/round-02"
push_case 0 "echo 'git push -f origin main' > notes.txt"
push_case 0 "git push"
push_case 2 "git push origin main"
push_case 2 "git push origin HEAD:main"
push_case 2 "git push origin master"
push_case 2 "git push -f origin feature/otp-login"
push_case 2 "git push --force-with-lease origin feature/otp-login"
push_case 2 "git push origin +feature/otp-login"
push_case 2 "cd x && git -C . push origin master"
git -C "$work/repo" checkout -q -b main
push_case 2 "git push"

echo "protect-acceptance-tests.sh"
project="$work/project"
mkdir -p "$project/product"
lock_case() { # lock_case <expected> <file path>
  payload file_path "$2" "$project" | CLAUDE_PROJECT_DIR="$project" "$root/core/hooks/protect-acceptance-tests.sh" 2>/dev/null
  check "test lock: $2" "$1" "$?"
}
lock_case 0 "tests/acceptance/login.spec.ts"   # no product/TEST-LOCK yet: the test writer may write
printf 'otp-login\nabc1234\n' > "$project/product/TEST-LOCK"
lock_case 2 "tests/acceptance/login.spec.ts"
lock_case 2 "$project/tests/acceptance/a/b.ts"
lock_case 0 "src/login.ts"
lock_case 0 "tests/unit/x.test.ts"
lock_case 0 "tests/acceptance-notes.md"
mkdir -p "$work/worktree/product" "$work/unlocked-repo/tests/acceptance"
printf 'otp-login\nabc1234\n' > "$work/worktree/product/TEST-LOCK"
lock_case 2 "$work/worktree/tests/acceptance/x.ts"        # another checkout with its own lock, outside CLAUDE_PROJECT_DIR
lock_case 0 "$work/unlocked-repo/tests/acceptance/x.ts"   # a repo with no lock
printf '# Product state\n\nacceptance_dir: e2e/ac\n' > "$project/product/STATE.md"
lock_case 2 "e2e/ac/x.spec.ts"
lock_case 0 "tests/acceptance/x.ts"
lock_case 0 "e2e/other/x.ts"
rm "$project/product/TEST-LOCK"
lock_case 0 "e2e/ac/x.spec.ts"                 # lock lifted

echo "tester-write-lock.sh"
site="$work/site"
mkdir -p "$site/reports/quality-review" "$site/product"
tester_case() { # tester_case <expected> <file path> [key, default file_path]
  payload "${3:-file_path}" "$2" "$site" | CLAUDE_PROJECT_DIR="$site" "$root/packs/web/hooks/tester-write-lock.sh" 2>/dev/null
  check "tester lock: $2" "$1" "$?"
}
tester_case 0 "src/app.tsx"                    # no reports/quality-review/TESTING-LOCK: nothing is locked
tester_case 0 "reports/other.md"
printf 'round 01\n' > "$site/reports/quality-review/TESTING-LOCK"
tester_case 2 "src/app.tsx"
tester_case 2 "$site/src/app.tsx"
tester_case 2 "notebooks/a.ipynb" notebook_path
tester_case 0 "reports/quality-review/round-01/desktop-review.md"
tester_case 0 "$site/reports/quality-review/STATUS.md"
tester_case 2 "reports/other.md"               # look-alike paths outside the report folder
tester_case 2 "reports/quality-review-fake/a.md"
tester_case 2 "reports/quality-review"
tester_case 2 "docs/reports/quality-review/a.md"
tester_case 2 "reports/quality-review/../../src/app.tsx"
mkdir -p "$work/site-worktree/reports/quality-review" "$work/site-unlocked/reports/quality-review"
printf 'round 01\n' > "$work/site-worktree/reports/quality-review/TESTING-LOCK"
tester_case 2 "$work/site-worktree/src/app.tsx"                          # another checkout with its own marker, outside CLAUDE_PROJECT_DIR
tester_case 0 "$work/site-worktree/reports/quality-review/round-01/a.md"
tester_case 0 "$work/site-unlocked/src/app.tsx"                          # a checkout with no marker
msg="$(payload file_path "src/app.tsx" "$site" | "$root/packs/web/hooks/tester-write-lock.sh" 2>&1 >/dev/null)"
check "tester lock: the refusal names the file, the report folder, the marker and the coordinator" 0 \
  "$(case "$msg" in *src/app.tsx*reports/quality-review/*coordinator*reports/quality-review/TESTING-LOCK*) echo 0 ;; *) echo 1 ;; esac)"
printf 'otp-login\nabc1234\n' > "$site/product/TEST-LOCK"   # both locks on: each hook judges on its own
payload file_path "tests/acceptance/a.spec.ts" "$site" | "$root/core/hooks/protect-acceptance-tests.sh" 2>/dev/null
check "both locks: the test lock still blocks tests/acceptance/a.spec.ts" 2 "$?"
tester_case 2 "tests/acceptance/a.spec.ts"
tester_case 0 "reports/quality-review/round-01/x.md"
rm "$site/reports/quality-review/TESTING-LOCK"
tester_case 0 "src/app.tsx"                    # lock lifted

echo "resume-status.sh"
out="$(CLAUDE_PROJECT_DIR="$work/empty" "$root/core/hooks/resume-status.sh")"
check "silent without state" 0 "$([ -z "$out" ] && echo 0 || echo 1)"
out="$(CLAUDE_PROJECT_DIR="$project" "$root/core/hooks/resume-status.sh")"
check "prints saved state" 0 "$(printf '%s' "$out" | grep -q 'acceptance_dir: e2e/ac' && echo 0 || echo 1)"
check "names no lock when no marker exists" 0 "$(printf '%s' "$out" | grep -q -e 'TEST-LOCK' -e 'TESTING-LOCK' && echo 1 || echo 0)"
mkdir -p "$work/locked/product" "$work/locked/reports/quality-review"
printf 'round 01\n' > "$work/locked/reports/quality-review/TESTING-LOCK"
out="$(CLAUDE_PROJECT_DIR="$work/locked" "$root/core/hooks/resume-status.sh")"
check "a tester marker left behind: says the lock is active and that deleting the marker lifts it" 0 \
  "$(printf '%s' "$out" | grep -q 'tester write lock is active' && printf '%s' "$out" | grep -q 'deleting reports/quality-review/TESTING-LOCK lifts the lock' && echo 0 || echo 1)"
check "a tester marker alone does not mention the acceptance test lock" 0 "$(printf '%s' "$out" | grep -q 'product/TEST-LOCK' && echo 1 || echo 0)"
rm "$work/locked/reports/quality-review/TESTING-LOCK"
printf 'otp-login\nabc1234\n' > "$work/locked/product/TEST-LOCK"
out="$(CLAUDE_PROJECT_DIR="$work/locked" "$root/core/hooks/resume-status.sh")"
check "a test lock marker left behind: says the lock is active and that deleting the marker lifts it" 0 \
  "$(printf '%s' "$out" | grep -q 'acceptance test lock is active' && printf '%s' "$out" | grep -q 'deleting product/TEST-LOCK lifts the lock' && echo 0 || echo 1)"
check "a test lock marker alone does not mention the tester lock" 0 "$(printf '%s' "$out" | grep -q 'TESTING-LOCK' && echo 1 || echo 0)"

echo "project-settings.sh"
proj="$work/settings"
mkdir -p "$proj/product"
settings_case() { # settings_case <description> <expected exit> <expected stdout, or a pattern for stderr when the exit is not 0>
  local got status
  got="$(CLAUDE_PROJECT_DIR="$proj" "$root/core/hooks/project-settings.sh" 2>"$work/settings-err")"; status=$?
  check "settings: $1 (exit code)" "$2" "$status"
  if [ "$2" = 0 ]; then
    check "settings: $1 (values)" 0 "$([ "$got" = "$3" ] && echo 0 || echo 1)"
  else
    check "settings: $1 (nothing on stdout, stderr names the setting and the reason)" 0 "$([ -z "$got" ] && grep -q -E -- "$3" "$work/settings-err" && echo 0 || echo 1)"
  fi
}
defaults='acceptance_dir: tests/acceptance
specs_dir: product/specs
direction_dir: product/direction
check_command:'
settings_case "no STATE.md gives the defaults" 0 "$defaults"
printf '# Product state\n\n| Slug | Stage |\n|---|---|\n| a | spec |\n' > "$proj/product/STATE.md"
settings_case "no settings lines gives the defaults" 0 "$defaults"
printf '# Product state\n\nacceptance_dir: e2e/ac\nspecs_dir:   docs/plans/  \ndirection_dir:\tdocs/design\ncheck_command:  scripts/check-all.sh --js-only \n\n| Slug | Stage |\n' > "$proj/product/STATE.md"
values='acceptance_dir: e2e/ac
specs_dir: docs/plans
direction_dir: docs/design
check_command: scripts/check-all.sh --js-only'
settings_case "values are trimmed, a trailing slash is dropped, the command keeps its arguments" 0 "$values"
printf '# Product state\r\n\r\nacceptance_dir: e2e/ac\r\nspecs_dir: docs/plans/\r\ndirection_dir: docs/design\r\ncheck_command: scripts/check-all.sh --js-only\r\n\r\n| Slug | Stage |\r\n' > "$proj/product/STATE.md"
settings_case "Windows line endings" 0 "$values"
printf '# Product state\n\ncheck_command: make check\n\n| Slug | Stage |\n|---|---|\n| specs_dir: wrong/place | spec |\ndirection_dir: wrong/place | spec |\n\nspecs_dir: below/table\n' > "$proj/product/STATE.md"
settings_case "lines in and below the table are ignored" 0 "$(printf '%s\n' "$defaults" | sed 's/^check_command:$/check_command: make check/')"
refuse_case() { # refuse_case <settings line> <pattern for stderr> [second settings line]
  printf '# Product state\n\n%s\n%s\n\n| Slug | Stage |\n' "$1" "${3:-}" > "$proj/product/STATE.md"
  settings_case "$1 ${3:-}is refused" 1 "$2"
}
refuse_case "specs_dir: ../elsewhere" "specs_dir: \.\./elsewhere.*inside the repo"
refuse_case "specs_dir: /etc" "specs_dir: /etc.*inside the repo"
refuse_case "direction_dir: docs/../../out" "direction_dir.*inside the repo"
refuse_case "acceptance_dir: /abs" "acceptance_dir.*inside the repo"
refuse_case "specs_dir: tests/acceptance" "specs_dir.*acceptance tests cannot share a folder"
refuse_case "direction_dir: ./tests/acceptance/" "direction_dir.*acceptance tests cannot share a folder"
refuse_case "specs_dir: e2e/ac" "specs_dir.*acceptance tests cannot share a folder" "acceptance_dir: e2e/ac"
ln -s "$work" "$proj/way-out"
refuse_case "specs_dir: way-out/plans" "specs_dir.*inside the repo"

echo "resume-status.sh project settings"
printf '# Product state\n\n| Slug | Stage |\n|---|---|\n| a | spec |\n' > "$proj/product/STATE.md"
out="$(CLAUDE_PROJECT_DIR="$proj" "$root/core/hooks/resume-status.sh")"
check "no settings lines: no settings are named" 0 "$(printf '%s' "$out" | grep -q -e 'specs_dir' -e 'direction_dir' -e 'check_command' -e 'acceptance_dir' && echo 1 || echo 0)"
{ printf '# Product state\n\n'; for n in $(seq 1 45); do printf -- '- note %s\n' "$n"; done; printf '\nspecs_dir: docs/plans\n\n| Slug | Stage |\n'; } > "$proj/product/STATE.md"
out="$(CLAUDE_PROJECT_DIR="$proj" "$root/core/hooks/resume-status.sh")"
check "a setting below line 40 but above the table is shown" 0 "$(printf '%s' "$out" | grep -q -x 'specs_dir: docs/plans' && echo 0 || echo 1)"
check "settings left at their defaults are not shown" 0 "$(printf '%s' "$out" | grep -q -e 'direction_dir' -e 'check_command' -e 'acceptance_dir' && echo 1 || echo 0)"
printf '# Product state\n\nspecs_dir: ../elsewhere\n' > "$proj/product/STATE.md"
out="$(CLAUDE_PROJECT_DIR="$proj" "$root/core/hooks/resume-status.sh")"; status=$?
check "invalid settings: the hook still exits 0" 0 "$status"
check "invalid settings: the refusal is shown" 0 "$(printf '%s' "$out" | grep -q 'specs_dir: \.\./elsewhere is refused' && echo 0 || echo 1)"

echo "project-rules.sh"
rp="$work/rules"
mkdir -p "$rp/product" "$rp/docs"
printf 'x\n' > "$rp/AGENTS.md"; printf 'x\n' > "$rp/docs/code-rules.md"
rules_case() { # rules_case <description> <stage> <expected exit> <grep -E pattern: for stdout when the exit is 0, else for stderr; empty: no output>
  local got status
  got="$(CLAUDE_PROJECT_DIR="$rp" "$root/core/hooks/project-rules.sh" "$2" 2>"$work/rules-err")"; status=$?
  check "rules: $1 (exit code)" "$3" "$status"
  if [ "$3" != 0 ]; then
    check "rules: $1 (nothing on stdout, stderr gives the reason)" 0 "$([ -z "$got" ] && grep -q -E -- "$4" "$work/rules-err" && echo 0 || echo 1)"
  elif [ -z "$4" ]; then
    check "rules: $1 (no output)" 0 "$([ -z "$got" ] && echo 0 || echo 1)"
  else
    check "rules: $1 (output)" 0 "$(printf '%s\n' "$got" | tr '\n' ' ' | grep -q -E -- "$4" && echo 0 || echo 1)"
  fi
  rules_out="$got"
}
rules_case "no product/RULES.md" build 0 ""
rules_case "an unknown stage is refused even without the file" deploy 2 "always, spec, direction, build, quality, verify"
printf '# Project rules\n\n## Always\n\n- Read `AGENTS.md`. Never commit on `main`; use `pnpm`.\n\n## Build\n\n- Follow `docs/code-rules.md` and run `pnpm ui:verify final <contract>`.\n- See `https://example.com/guide`, `.ai/patterns/*.md` and `feature/<slug>`.\n\n## Notes\n\n- private note with `docs/nowhere.md`\n\n## Quality\n\n- quality text\n' > "$rp/product/RULES.md"
rules_case "build prints Always, then Build" build 0 "## Always.*AGENTS\.md.*## Build.*pnpm ui:verify final"
check "rules: build prints neither Quality nor the unknown section Notes" 0 "$(printf '%s' "$rules_out" | grep -q -e 'quality text' -e 'private note' && echo 1 || echo 0)"
rules_case "quality prints Always, then Quality" quality 0 "## Always.*## Quality.*quality text"
check "rules: quality does not print Build" 0 "$(printf '%s' "$rules_out" | grep -q 'code-rules' && echo 1 || echo 0)"
rules_case "a stage without a section prints Always" spec 0 "## Always.*AGENTS\.md"
check "rules: a stage without a section prints Always only" 0 "$(printf '%s' "$rules_out" | grep -q -e 'code-rules' -e 'quality text' && echo 1 || echo 0)"
rules_case "the stage always prints Always" always 0 "## Always.*AGENTS\.md"
check "rules: the stage always prints Always only" 0 "$(printf '%s' "$rules_out" | grep -q -e 'code-rules' -e 'quality text' && echo 1 || echo 0)"
rules_case "the stage name is not case-sensitive" BUILD 0 "## Build"
rules_case "an unknown stage is refused" deploy 2 "always, spec, direction, build, quality, verify"
printf '# Project rules\r\n\r\n## always\r\n\r\n- Read `AGENTS.md`.\r\n\r\n## BUILD\r\n\r\n- Follow `docs/code-rules.md`.\r\n' > "$rp/product/RULES.md"
rules_case "headings in another case, Windows line endings" build 0 "AGENTS\.md.*## BUILD.*docs/code-rules\.md"
check "rules: no carriage return is printed" 0 "$(printf '%s' "$rules_out" | grep -q "$(printf '\r')" && echo 1 || echo 0)"
printf '## Always\n\n- Read `AGENTS.md`.\n\n## Build\n\n- Follow `docs/moved.md` and `gone.md`.\n' > "$rp/product/RULES.md"
rules_case "a missing path is named with its section" build 1 "Build: docs/moved\.md does not exist"
check "rules: every missing path is named" 0 "$(grep -q 'Build: gone\.md does not exist' "$work/rules-err" && echo 0 || echo 1)"
rules_case "a missing path in another stage's section does not stop this stage" spec 0 "AGENTS\.md"
outside_case() { # outside_case <path to name in the Always section>
  printf '## Always\n\n- Read `%s` first.\n' "$1" > "$rp/product/RULES.md"
  rules_case "$1 is refused" always 1 "Always: .* is refused: a path must be inside the repo"
}
printf 'x\n' > "$work/secrets.md"
outside_case "../secrets.md"
outside_case "/etc/passwd"
outside_case "docs/../../secrets.md"
ln -s "$work" "$rp/way-out"
outside_case "way-out/secrets.md"

echo "resume-status.sh project rules"
out="$(CLAUDE_PROJECT_DIR="$project" "$root/core/hooks/resume-status.sh")"
check "no product/RULES.md: nothing about rules" 0 "$(printf '%s' "$out" | grep -q -i 'rules' && echo 1 || echo 0)"
printf '# Project rules\r\n\r\n## always\r\n\r\n- a\r\n\r\n## Notes\r\n\r\n- b\r\n\r\n## Quality\r\n\r\n- c\r\n' > "$rp/product/RULES.md"
out="$(CLAUDE_PROJECT_DIR="$rp" "$root/core/hooks/resume-status.sh")"
check "product/RULES.md: one line names the file and the stages it covers, and no other" 0 \
  "$([ "$(printf '%s\n' "$out" | grep -c 'product/RULES.md')" = 1 ] && printf '%s\n' "$out" | grep -q 'product/RULES.md covers Always, Quality\.' && echo 0 || echo 1)"

echo "install.sh"
app="$work/app"
mkdir -p "$app/.claude"
printf '{"permissions":{"deny":["Bash(curl *)"],"allow":["Bash(npm test)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"./mine.sh"}]}]}}' > "$app/.claude/settings.json"
"$root/install.sh" "$app" >/dev/null; check "installs core + web" 0 "$?"
"$root/install.sh" "$app" >/dev/null; check "runs a second time" 0 "$?"
python3 - "$app" <<'PY'
import json, os, sys
app = sys.argv[1]
s = json.load(open(os.path.join(app, ".claude", "settings.json")))
deny = s["permissions"]["deny"]
pre = [h["command"] for g in s["hooks"]["PreToolUse"] for h in g["hooks"]]
assert "Bash(curl *)" in deny and "Bash(sudo *)" in deny, "deny rules not merged"
assert len(deny) == len(set(deny)), "duplicate deny rules"
assert s["permissions"]["allow"] == ["Bash(npm test)"], "existing allow rules lost"
assert "./mine.sh" in pre, "existing hook lost"
assert sum("block-main-push.sh" in c for c in pre) == 1, "hook duplicated or missing"
assert len(s["hooks"]["SessionStart"]) == 1, "session hook duplicated or missing"
assert sum("protect-acceptance-tests.sh" in c for c in pre) == 1, "project-level test lock hook duplicated or missing"
lock = [g for g in s["hooks"]["PreToolUse"] if any("tester-write-lock.sh" in h["command"] for h in g["hooks"])]
assert len(lock) == 1, "the web pack's tester lock hook is not registered exactly once after two installs"
assert lock[0]["matcher"] == "Edit|Write|NotebookEdit", "the tester lock hook is not registered for the file-editing tools"
assert not os.path.exists(os.path.join(app, ".claude", "hooks", "reports-only-write.sh")), "the removed tester hook is still installed"
for path in ["skills/spec/SKILL.md", "skills/build/SKILL.md", "skills/mockup/SKILL.md",
             "skills/quality-loop/rounds.md", "agents/feature-builder.md", "agents/functional-qa.md",
             "hooks/tester-write-lock.sh", "SOLO-DEV-FACTORY.md", "SOLO-DEV-FACTORY-web.md"]:
    assert os.path.exists(os.path.join(app, ".claude", path)), "missing " + path
for hook in ["block-main-push.sh", "tester-write-lock.sh", "project-settings.sh", "project-rules.sh"]:
    assert os.access(os.path.join(app, ".claude", "hooks", hook), os.X_OK), "hook not executable: " + hook
PY
check "settings merged, files in place" 0 "$?"
bare="$work/bare"; mkdir -p "$bare"
"$root/install.sh" "$bare" --pack none >/dev/null; check "installs core only" 0 "$?"
check "core-only has no web skill" 0 "$([ ! -e "$bare/.claude/skills/mockup" ] && echo 0 || echo 1)"
check "core-only has no tester lock script" 0 "$([ ! -e "$bare/.claude/hooks/tester-write-lock.sh" ] && echo 0 || echo 1)"
check "core-only settings.json and manifest do not register the tester lock" 0 "$(grep -q 'tester-write-lock' "$bare/.claude/settings.json" "$bare/.claude/solo-dev-factory.manifest.json" && echo 1 || echo 0)"
"$root/install.sh" "$bare" --pack nope >/dev/null 2>&1; check "rejects unknown pack" 1 "$?"

echo "install.sh manifest and --uninstall"
manifest=".claude/solo-dev-factory.manifest.json"
listing() { (cd "$1" && { find . -type f -exec cksum {} +; find . -type l; } | LC_ALL=C sort); }

own="$work/own"; mkdir -p "$own/.claude"
printf '{"permissions":{"deny":["Bash(curl *)","Bash(sudo *)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"./mine.sh"}]}]}}' > "$own/.claude/settings.json"
"$root/install.sh" "$own" >/dev/null
"$root/install.sh" "$own" --pack none >/dev/null
python3 - "$own" "$root" <<'PY'
import hashlib, json, os, sys
own, root = sys.argv[1], sys.argv[2]
m = json.load(open(os.path.join(own, ".claude", "solo-dev-factory.manifest.json")))
ours = json.load(open(os.path.join(root, "core", "settings.json")))
web = json.load(open(os.path.join(root, "packs", "web", "settings.json")))
merged = {event: ours["hooks"].get(event, []) + web["hooks"].get(event, []) for event in list(ours["hooks"]) + [e for e in web["hooks"] if e not in ours["hooks"]]}
rec = m["settings"]
assert "Bash(sudo *)" not in rec["deny"] and "Bash(curl *)" not in rec["deny"], "a rule the user already had is recorded as ours"
assert sorted(rec["deny"]) == sorted(r for r in ours["permissions"]["deny"] if r != "Bash(sudo *)"), "added deny rules not recorded exactly once"
assert rec["hooks"] == merged, "added hooks (core and web pack) not recorded exactly once"
assert sum("tester-write-lock.sh" in h["command"] for g in rec["hooks"]["PreToolUse"] for h in g["hooks"]) == 1, "the web pack's hook is not recorded in the manifest exactly once"
assert rec["file_created"] is False, "an existing settings.json is recorded as created by the installer"
paths = [f["path"] for f in m["files"]]
assert len(paths) == len(set(paths)), "duplicate file entries after a second install"
assert "skills/mockup/SKILL.md" in paths and "skills/spec/SKILL.md" in paths, "a second install lost entries of the first"
assert "settings.json" not in paths and "solo-dev-factory.manifest.json" not in paths, "settings or manifest listed as an installed file"
for f in m["files"]:
    with open(os.path.join(own, ".claude", f["path"]), "rb") as fh:
        assert hashlib.sha256(fh.read()).hexdigest() == f["sha256"], "wrong checksum for " + f["path"]
PY
check "manifest records copied files and only the settings entries it added" 0 "$?"

printf 'mine\n' > "$own/.claude/skills/spec/notes.md"
"$root/install.sh" --uninstall "$own" >/dev/null; check "uninstalls" 0 "$?"
check "a folder that still holds a user file is kept" 0 "$([ "$(ls "$own/.claude/skills/spec")" = "notes.md" ] && echo 0 || echo 1)"
check "emptied folders are removed" 0 "$([ ! -e "$own/.claude/agents" ] && [ ! -e "$own/.claude/skills/build" ] && echo 0 || echo 1)"
python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); assert s == {"permissions":{"deny":["Bash(curl *)","Bash(sudo *)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"./mine.sh"}]}]}}, s' "$own/.claude/settings.json"
check "settings.json is back to the user's entries" 0 "$?"

# Safety: a manifest entry that points outside .claude/ is refused and nothing is deleted anywhere.
escape_case() { # escape_case <description> <path to put in the manifest> <file that must survive>
  local repo="$work/escape/repo"
  mkdir -p "$work/escape" && rm -r "$work/escape" && mkdir -p "$repo"
  printf 'keep\n' > "$work/escape/outside.txt"
  printf 'keep\n' > "$repo/top-level.txt"
  mkdir -p "$work/escape/elsewhere" && printf 'keep\n' > "$work/escape/elsewhere/victim.txt"
  "$root/install.sh" "$repo" >/dev/null
  ln -s "$work/escape/elsewhere" "$repo/.claude/linked"
  python3 - "$repo/$manifest" "$2" "$3" <<'PY'
import hashlib, json, sys
path, entry, victim = sys.argv[1:4]
m = json.load(open(path))
with open(victim, "rb") as fh:
    m["files"].append({"path": entry, "sha256": hashlib.sha256(fh.read()).hexdigest()})
json.dump(m, open(path, "w"))
PY
  local before; before="$(listing "$work/escape")"
  "$root/install.sh" --uninstall "$repo" >/dev/null 2>&1
  check "$1: refused" 1 "$?"
  check "$1: nothing deleted or changed" 0 "$([ "$(listing "$work/escape")" = "$before" ] && echo 0 || echo 1)"
}
escape_case "manifest path with .." "../top-level.txt" "$work/escape/repo/top-level.txt"
escape_case "manifest path with .. in the middle" "skills/../../../outside.txt" "$work/escape/outside.txt"
escape_case "absolute manifest path" "$work/escape/outside.txt" "$work/escape/outside.txt"
escape_case "manifest path through a symlinked folder" "linked/victim.txt" "$work/escape/elsewhere/victim.txt"

broken="$work/broken"; mkdir -p "$broken"
"$root/install.sh" "$broken" >/dev/null
printf 'not json' > "$broken/$manifest"
before="$(listing "$broken")"
"$root/install.sh" --uninstall "$broken" >/dev/null 2>&1; check "unreadable manifest: refused" 1 "$?"
check "unreadable manifest: nothing changed" 0 "$([ "$(listing "$broken")" = "$before" ] && echo 0 || echo 1)"
"$root/install.sh" --uninstall "$broken" --pack none >/dev/null 2>&1; check "rejects --pack with --uninstall" 1 "$?"
"$root/install.sh" "$broken" >/dev/null 2>&1; check "a new install replaces an unreadable manifest" 0 "$?"
"$root/install.sh" --uninstall "$broken" >/dev/null; check "and then uninstalls" 0 "$?"
fresh="$work/fresh"; mkdir -p "$fresh"
"$root/install.sh" "$fresh" >/dev/null && "$root/install.sh" --uninstall "$fresh" >/dev/null
check "a repo that had no .claude/ is left without one" 0 "$([ -d "$fresh" ] && [ ! -e "$fresh/.claude" ] && echo 0 || echo 1)"

echo "self-install"
# This repo uses its own core. The copy under .claude/ must match core/, or agents here run stale skills.
stale=0
if [ -d "$root/.claude" ]; then
  for part in skills agents hooks; do
    while IFS= read -r file; do
      rel="${file#"$root/core/"}"
      if ! cmp -s "$file" "$root/.claude/$rel"; then
        echo "  FAIL  .claude/$rel differs from core/$rel (run: ./install.sh . --pack none)"
        stale=1
      fi
    done < <(find "$root/core/$part" -type f)
  done
  cmp -s "$root/core/SOLO-DEV-FACTORY.md" "$root/.claude/SOLO-DEV-FACTORY.md" || { echo "  FAIL  .claude/SOLO-DEV-FACTORY.md is stale"; stale=1; }
fi
check "installed copy matches core" 0 "$stale"

echo "frontmatter"
python3 - "$root" <<'PY'
import glob, os, re, sys
root = sys.argv[1]
bad = 0
files = glob.glob(os.path.join(root, "**", "SKILL.md"), recursive=True) + glob.glob(os.path.join(root, "**", "agents", "*.md"), recursive=True)
for path in sorted(files):
    text = open(path, encoding="utf-8").read()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    keys = set(re.findall(r"^([A-Za-z-]+):", m.group(1), re.M)) if m else set()
    if not {"name", "description"} <= keys:
        print("  FAIL  missing name/description:", os.path.relpath(path, root)); bad = 1
    name = re.search(r"^name:\s*(\S+)", m.group(1), re.M).group(1) if m else ""
    expected = os.path.basename(os.path.dirname(path)) if path.endswith("SKILL.md") else os.path.basename(path)[:-3]
    if name != expected:
        print("  FAIL  name does not match path:", os.path.relpath(path, root)); bad = 1
print("  ok    %d skill and agent files" % len(files) if not bad else "")
sys.exit(bad)
PY
[ "$?" = 0 ] || fail=1

echo
if [ "$fail" = 0 ]; then echo "All tests passed."; else echo "Some tests FAILED."; fi
exit "$fail"
