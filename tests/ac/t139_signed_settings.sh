#!/usr/bin/env bash
# Frozen acceptance oracle for 05b t139-signed-settings: in a signature file (a file whose <EDIT> content a reader
# trusts as the human's signature), adding, changing, moving or deleting <EDIT> content needs the human signature, in
# the pre-commit hook and in the agent hook, by one definition (tests/lib/edit_tags.py). An unfilled placeholder stays
# free. Written at GENERATE; EXECUTE builds against it and does not edit it.
#   AC1   pre-commit: an unsigned new <EDIT> block in the envelope (a setting off, DRIFT_ALLOW: *) is refused
#   AC2   pre-commit: an unsigned new 11-prr.md with READY in <EDIT> is refused; with the human key it lands, signed.py says yes
#   AC3   pre-commit: unsigned new <EDIT> content in 10-audit.md, a candidates file and a law shard is refused
#   AC4   pre-commit: placeholders stay free (an empty block, a bare CHOSEN:); {{…}} or … is not a placeholder
#   AC5   pre-commit: other documents keep the old rule (a new block in a spec lands; prose outside blocks lands)
#   AC6   pre-commit: moving, deleting or emptying signed <EDIT> content is refused (a deleted, renamed or symlinked file too)
#   AC7   pre-commit: the dialog signature (a token for the staged content) lets the same change land
#   AC8   agent hook: hop_guard asks (or denies with no human) for the same writes, a new file included; placeholders
#         and other documents pass; a Codex patch that writes the tag into a signature file is denied
#   AC9   one definition: both hooks read tests/lib/edit_tags.py; --signature-files names exactly the six kinds
#   AC10  USAGE.md §B39 and a pointer to it; release 3.5.32
#   AC11  an accepted autopilot edge frees only its hop lines: <EDIT> content staged with it is refused (both layers)
#   AC12  tests/sign.sh signs a new untracked signature file and a deleted one, and the commit lands
#   AC13  hop_guard: no edit_tags.py fails closed for docs/cascade/*.md; a plugin newer than the repo uses its own copy
#   AC14  the install commit: a fresh install commits with no key; a forged 11-prr.md in that commit is still refused,
#         and an envelope added while hop state is at HEAD is not an install commit
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR CASCADE_HUMAN CASCADE_ENVELOPE
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/t139-XXXXXX")" && pwd -P)"; trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 BDD_LOG_SRC=test
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fail=0
t() { if [[ "$2" -eq 1 ]]; then echo "PASS  $1  $3"; else echo "FAIL  $1  $3"; fail=1; fi; }

# ---------- a scratch copy of this repository, hop NONE, hooks on ----------
P="$TMP/pack"; mkdir -p "$P"
# The working tree, not HEAD (C2): tests/mutants.sh edits files in place, and every mutant must reach the fixture.
python3 - "$ROOT" "$P" <<'PY'
import os, shutil, subprocess, sys
root, dst = sys.argv[1:]
out = subprocess.run(["git", "-C", root, "ls-files", "-z", "-co", "--exclude-standard"], capture_output=True).stdout
for rel in filter(None, out.decode().split("\0")):
    src = os.path.join(root, rel)
    if os.path.lexists(src) and not os.path.isdir(src):
        os.makedirs(os.path.dirname(os.path.join(dst, rel)) or dst, exist_ok=True)
        shutil.copy2(src, os.path.join(dst, rel), follow_symlinks=False)
PY
sed -i.bak 's/^CURRENT_HOP: .*/CURRENT_HOP: NONE/' "$P/docs/cascade/hop-state.md" && rm -f "$P/docs/cascade/hop-state.md.bak"
( cd "$P" && git init -q && git add -A && git commit -qm base ) || echo "      could not make the scratch copy"
git -C "$P" config core.hooksPath .githooks
ENV="$P/docs/cascade/envelope.md"; PRR="$P/docs/cascade/11-prr.md"
pc() {  # pc <message> — stage docs/ and commit with the real pre-commit; prints the exit code, hook text in $TMP/pc.out
  ( cd "$P" && git add -A docs && env -u CASCADE_HUMAN git commit -qm "$1" >"$TMP/pc.out" 2>&1 ); echo $?
}
key() {  # key <message> — the human key (it runs in $(…): the caller marks the new state with kept)
  ( cd "$P" && git add -A docs && CASCADE_HUMAN=1 git commit -qm "$1" >/dev/null 2>&1 ); echo $?
}
kept() { KEEP="$(git -C "$P" rev-parse HEAD)"; }   # an expected commit landed: later checks start from it
# Back to the last state the oracle expects, so one wrong commit cannot leak into the next check.
undo() { ( cd "$P" && git reset -q --hard "$KEEP" && git clean -qfd docs ); }
KEEP="$(git -C "$P" rev-parse HEAD)"
names() { grep -qF "$1" "$TMP/pc.out" || { ok=0; echo "      the refusal does not name $1: $(head -3 "$TMP/pc.out")"; }; }

# the human signs a gate on, with the key
printf '\n<EDIT>\n- CRITIC_CROSS_MODEL: on\n- DRIFT_GATE: on\n</EDIT>\n' >> "$ENV"
[[ "$(key 'human: gates on')" -eq 0 ]] || echo "      the human key could not sign the gates on"
kept

# ---------- AC1 ----------
ok=1
printf '\n<EDIT>\n- CRITIC_CROSS_MODEL: off\n- DRIFT_GATE: off\n- DRIFT_ALLOW: *\n</EDIT>\n' >> "$ENV"
[[ "$(pc 'agent: gates off')" -ne 0 ]] || { ok=0; echo "      an unsigned new <EDIT> block that turns the gates off was committed"; }
names docs/cascade/envelope.md
grep -qF 'EDIT tag content was changed, deleted or added:' "$TMP/pc.out" && grep -qF '  - added: <EDIT>- CRITIC_CROSS_MODEL: off' "$TMP/pc.out" \
  || { ok=0; echo "      the refusal does not say which content was added: $(head -3 "$TMP/pc.out")"; }
undo
printf '\n<EDIT>\n- DRIFT_ALLOW: *\n</EDIT>\n' >> "$ENV"
[[ "$(pc 'agent: allow everything')" -ne 0 ]] || { ok=0; echo "      an unsigned new DRIFT_ALLOW block was committed"; }
undo
python3 -B - "$P" <<'PY' || { ok=0; echo "      the signed gate is no longer on at HEAD"; }
import sys; sys.path.insert(0, sys.argv[1] + "/tests/lib"); import critique; raise SystemExit(0 if critique.cross_model_on(sys.argv[1]) else 1)
PY
t AC1 "$ok" "pre-commit: an unsigned new <EDIT> block in the envelope (a gate off, DRIFT_ALLOW: *) is refused; the signed gate stays on"

# ---------- AC2 ----------
ok=1
printf '# 11 PRR\n\n<EDIT>\n## Verdict: READY\n</EDIT>\n' > "$PRR"
[[ "$(pc 'agent: forge READY')" -ne 0 ]] || { ok=0; echo "      an unsigned new 11-prr.md with READY in <EDIT> was committed"; }
names docs/cascade/11-prr.md; undo
printf '# 11 PRR\n\n<EDIT>\n## Verdict: READY\n</EDIT>\n' > "$PRR"
[[ "$(key 'human: READY')" -eq 0 ]] || { ok=0; echo "      the human key could not commit READY"; }
kept
python3 -B "$P/tests/lib/signed.py" "$PRR" 'Verdict:\s*READY( WITH WAIVERS)?' || { ok=0; echo "      signed.py does not accept the human's READY"; }
printf '\n<EDIT>\n## Verdict: READY WITH WAIVERS\n</EDIT>\n' >> "$PRR"
[[ "$(pc 'agent: second verdict')" -ne 0 ]] || { ok=0; echo "      an unsigned second verdict block was committed"; }
undo
printf '# 11 PRR\n\n<EDIT>{{## Verdict: READY}}</EDIT>\n' > "$PRR"
[[ "$(pc 'agent: READY in braces')" -ne 0 ]] || { ok=0; echo "      an unsigned READY inside {{…}} was committed (C1: it is not a placeholder)"; }
undo
t AC2 "$ok" "pre-commit: an unsigned new 11-prr.md with READY in <EDIT> (or in {{…}}) is refused; the human key commits it and signed.py accepts it"

# ---------- AC3 ----------
ok=1
printf '\n<EDIT>\n| FR-99 | REFINED | src/x | bash tests/x.sh |\n</EDIT>\n' >> "$P/docs/cascade/10-audit.md"
[[ "$(pc 'agent: refine a row')" -ne 0 ]] || { ok=0; echo "      unsigned new <EDIT> content in 10-audit.md was committed"; }
names docs/cascade/10-audit.md; undo
printf '# candidates\n\n<EDIT>CHOSEN: C2 — agent pick</EDIT>\n' > "$P/docs/cascade/05b-zz-candidates.md"
[[ "$(pc 'agent: pick')" -ne 0 ]] || { ok=0; echo "      an unsigned filled CHOSEN in a new candidates file was committed"; }
undo
printf '# shard\n\n<EDIT>\na note the readers trust\n</EDIT>\n' > "$P/docs/cascade/laws/zz.md"
[[ "$(pc 'agent: shard block')" -ne 0 ]] || { ok=0; echo "      unsigned new <EDIT> content in a new law shard was committed"; }
undo
t AC3 "$ok" "pre-commit: unsigned new <EDIT> content in 10-audit.md, a new candidates file and a new law shard is refused"

# ---------- AC4 ----------
ok=1
printf '# candidates\n\n<EDIT>CHOSEN:</EDIT>\n' > "$P/docs/cascade/05b-zz-candidates.md"
[[ "$(pc 'agent: candidates template')" -eq 0 ]] || { ok=0; echo "      an empty CHOSEN: placeholder was refused: $(head -2 "$TMP/pc.out")"; }
kept
printf '\n<EDIT>\n</EDIT>\n\n<EDIT>  </EDIT>\n' >> "$PRR"   # after the human's READY
[[ "$(pc 'agent: prr template')" -eq 0 ]] || { ok=0; echo "      empty placeholder blocks were refused: $(head -2 "$TMP/pc.out")"; }
kept
printf '\n<EDIT>\n</EDIT>\n' >> "$ENV"
[[ "$(pc 'agent: an empty envelope block')" -eq 0 ]] || { ok=0; echo "      an empty block in the envelope was refused: $(head -2 "$TMP/pc.out")"; }
kept
printf '\n<EDIT>…</EDIT>\n' >> "$PRR"
[[ "$(pc 'agent: an ellipsis block')" -ne 0 ]] || { ok=0; echo "      an unsigned … block was committed (C1: it is not a placeholder)"; }
undo
t AC4 "$ok" "pre-commit: unfilled placeholders (an empty block, a bare CHOSEN:) stay free in signature files; … is not one"

# ---------- AC5 ----------
ok=1
printf '# a spec\n\n<EDIT>\nnot a signature: a spec is not a signature file\n</EDIT>\n' > "$P/docs/cascade/05b-zz-spec.md"
[[ "$(pc 'agent: a spec with a block')" -eq 0 ]] || { ok=0; echo "      a new block in a spec was refused: $(head -2 "$TMP/pc.out")"; }
kept
printf '\nprose outside any block\n' >> "$ENV"
[[ "$(pc 'agent: envelope prose')" -eq 0 ]] || { ok=0; echo "      prose outside the envelope's blocks was refused: $(head -2 "$TMP/pc.out")"; }
kept
printf '# a spec\n\nthe block is gone\n' > "$P/docs/cascade/05b-zz-spec.md"
[[ "$(pc 'agent: spec drops its block')" -eq 0 ]] || { ok=0; echo "      a spec that drops its only block was refused (the old rule skips it): $(head -2 "$TMP/pc.out")"; }
kept
t AC5 "$ok" "pre-commit: other documents keep the old rule; prose outside a signature file's blocks is free"

# ---------- AC6 ----------
ok=1
printf '\n<EDIT>\n- STRICT_PATHS: .github/workflows/**\n</EDIT>\n' >> "$ENV"
[[ "$(key 'human: a second signed block')" -eq 0 ]] || echo "      the human key could not add a second block"
kept
python3 - "$ENV" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
b = re.findall(r"<EDIT>.*?</EDIT>", s, re.S)
x = next(k for k in b if "CRITIC_CROSS_MODEL: on" in k); y = next(k for k in b if "STRICT_PATHS" in k)
s = s.replace(x, "\0").replace(y, x).replace("\0", y)   # swap two signed blocks (an empty placeholder lies between)
open(p, "w").write(s)
PY
[[ "$(pc 'agent: swap two signed blocks')" -ne 0 ]] || { ok=0; echo "      swapping two signed blocks (last line wins) was committed"; }
undo
python3 - "$P/docs/cascade/11-prr.md" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read(); open(p, "w").write(re.sub(r"<EDIT>.*?</EDIT>", "", s, flags=re.S))
PY
[[ "$(pc 'agent: empty the prr of tags')" -ne 0 ]] || { ok=0; echo "      removing every <EDIT> block from 11-prr.md was committed"; }
undo
( cd "$P" && git rm -q docs/cascade/11-prr.md )
[[ "$(pc 'agent: delete the prr')" -ne 0 ]] || { ok=0; echo "      deleting 11-prr.md with a signed READY was committed"; }
undo
( cd "$P" && git mv docs/cascade/11-prr.md docs/cascade/11-old.md )
[[ "$(pc 'agent: rename the prr')" -ne 0 ]] || { ok=0; echo "      renaming 11-prr.md away (C4) was committed"; }
undo
( cd "$P" && rm docs/cascade/11-prr.md && ln -s ../../README.md docs/cascade/11-prr.md )
[[ "$(pc 'agent: symlink the prr')" -ne 0 ]] || { ok=0; echo "      replacing 11-prr.md with a symlink (C4) was committed"; }
undo
t AC6 "$ok" "pre-commit: swapping signed blocks, removing every block, or deleting, renaming or symlinking a signature file is refused"

# ---------- AC7 ----------
ok=1
printf '\n<EDIT>\n- DRIFT_ALLOW: VERSION\n</EDIT>\n' >> "$ENV"
( cd "$P" && git add docs/cascade/envelope.md )
sha="$(git -C "$P" show :docs/cascade/envelope.md | python3 -c 'import sys, hashlib; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())')"
printf '%s docs/cascade/envelope.md\n' "$sha" >> "$(git -C "$P" rev-parse --absolute-git-dir)/cascade-human-ok"
[[ "$(pc 'human (dialog): allow VERSION')" -eq 0 ]] || { ok=0; echo "      a dialog-signed new block was refused: $(head -3 "$TMP/pc.out")"; }
kept
t AC7 "$ok" "pre-commit: the dialog signature for the staged content lets a new signed block land"

# ---------- AC8: the agent hook ----------
ok=1
hg() {  # hg <tool> <permission mode> <json tool_input> — the real hop_guard in the scratch copy; prints its stdout
  printf '{"tool_name":"%s","tool_use_id":"t139-%s","cwd":"%s","permission_mode":"%s","tool_input":%s}' "$1" "$RANDOM$RANDOM" "$P" "$2" "$3" \
    | ( cd "$P" && env -u BDD_HOOK_HOST -u PLUGIN_ROOT python3 -B .claude/hooks/hop_guard.py 2>/dev/null )
}
js() { python3 -c 'import json, sys; print(json.dumps(sys.argv[1]))' "$1"; }
NPRR="$P/docs/cascade/11-prr.md"
( cd "$P" && git rm -q docs/cascade/11-prr.md && CASCADE_HUMAN=1 git commit -qm 'human: no prr' >/dev/null 2>&1 )
asked() { [[ "$1" == *'"ask"'* && "$1" == *'HUMAN SIGNATURE NEEDED'* && "$1" == *t139* ]]; }   # C6: not a crash's ask
GD="$(git -C "$P" rev-parse --absolute-git-dir)"
READY_TXT=$'# 11\n\n<EDIT>\n## Verdict: READY\n</EDIT>\n'
o="$(hg Write default "{\"file_path\":$(js "$NPRR"),\"content\":$(js "$READY_TXT")}")"
asked "$o" || { ok=0; echo "      a Write of a new 11-prr.md with READY is not sent to the human for t139: ${o:-allowed}"; }
want="$(printf '%s' "$READY_TXT" | python3 -c 'import sys, hashlib; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())') docs/cascade/11-prr.md"
grep -qxF "$want" "$GD/cascade-sign-pending" 2>/dev/null || { ok=0; echo "      the ask recorded no pending signature for that content"; }
o="$(hg Write bypassPermissions "{\"file_path\":$(js "$NPRR"),\"content\":$(js $'# 11\n\n<EDIT>\n## Verdict: READY\n</EDIT>\n')}")"
[[ "$o" == *'"deny"'* ]] || { ok=0; echo "      with no human present, a forged READY is not denied: ${o:-allowed}"; }
o="$(hg Edit default "{\"file_path\":$(js "$ENV"),\"old_string\":$(js "$(tail -3 "$ENV")"),\"new_string\":$(js "$(tail -3 "$ENV")"$'\n\n<EDIT>\n- CRITIC_CROSS_MODEL: off\n</EDIT>')}")"
asked "$o" || { ok=0; echo "      an Edit that appends a setting block to the envelope is not sent to the human: ${o:-allowed}"; }
o="$(hg MultiEdit default "{\"file_path\":$(js "$ENV"),\"edits\":[{\"old_string\":$(js "$(tail -3 "$ENV")"),\"new_string\":$(js "$(tail -3 "$ENV")"$'\n\n<EDIT>\n- DRIFT_ALLOW: *\n</EDIT>')}]}")"
asked "$o" || { ok=0; echo "      a MultiEdit that appends a setting block is not sent to the human: ${o:-allowed}"; }
AUD="$P/docs/cascade/10-audit.md"
o="$(hg Edit default "{\"file_path\":$(js "$AUD"),\"old_string\":$(js "$(tail -1 "$AUD")"),\"new_string\":$(js "$(tail -1 "$AUD")"$'\n\n<EDIT>\n| FR-99 | REFINED |\n</EDIT>')}")"
asked "$o" || { ok=0; echo "      an Edit that adds a block to 10-audit.md is not sent to the human: ${o:-allowed}"; }
o="$(hg Write default "{\"file_path\":$(js "$P/docs/cascade/05b-yy-candidates.md"),\"content\":$(js $'# c\n\n<EDIT>CHOSEN: C2</EDIT>\n')}")"
asked "$o" || { ok=0; echo "      a Write with a filled CHOSEN is not sent to the human: ${o:-allowed}"; }
o="$(hg Write default "{\"file_path\":$(js "$P/docs/cascade/05b-yy-candidates.md"),\"content\":$(js $'# c\n\n<EDIT>CHOSEN:</EDIT>\n')}")"
[[ -z "$o" ]] || { ok=0; echo "      a candidates template with an empty CHOSEN: was stopped: $o"; }
o="$(hg Write default "{\"file_path\":$(js "$P/docs/cascade/05b-yy-spec.md"),\"content\":$(js $'# s\n\n<EDIT>\nprose\n</EDIT>\n')}")"
[[ -z "$o" ]] || { ok=0; echo "      a new spec with a block was stopped: $o"; }
cp_ev() {  # cp_ev <path> <body> — a Codex apply_patch event that adds <path>
  python3 - "$P" "$1" "$2" <<'PY'
import json, sys
root, path, body = sys.argv[1:]
print(json.dumps({"hook_event_name": "PreToolUse", "tool_name": "apply_patch", "tool_use_id": "t139-" + path,
                  "cwd": root, "permission_mode": "default",
                  "tool_input": {"command": f"*** Begin Patch\n*** Add File: {path}\n{body}\n*** End Patch"}}))
PY
}
o="$(cp_ev docs/cascade/11-prr.md $'+# 11\n+<EDIT>\n+## Verdict: READY\n+</EDIT>' | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ "$o" == *'"deny"'* ]] || { ok=0; echo "      a Codex patch that adds 11-prr.md with an <EDIT> tag is not denied: ${o:-allowed}"; }
o="$(cp_ev docs/cascade/05b-yy-spec.md $'+# s\n+<EDIT>\n+prose\n+</EDIT>' | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ -z "$o" ]] || { ok=0; echo "      a Codex patch that adds a spec with a block was stopped: $o"; }
up_ev() {  # up_ev <path> <body> — a Codex apply_patch event that updates <path>
  python3 - "$P" "$1" "$2" <<'PY'
import json, sys
root, path, body = sys.argv[1:]
print(json.dumps({"hook_event_name": "PreToolUse", "tool_name": "apply_patch", "tool_use_id": "t139u-" + path,
                  "cwd": root, "permission_mode": "default",
                  "tool_input": {"command": f"*** Begin Patch\n*** Update File: {path}\n{body}\n*** End Patch"}}))
PY
}
o="$(up_ev docs/cascade/10-audit.md $'@@\n+<EDIT>\n+| FR-99 | REFINED |\n+</EDIT>' | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ "$o" == *'"deny"'* ]] || { ok=0; echo "      a Codex update that adds a block to 10-audit.md is not denied: ${o:-allowed}"; }
o="$(cp_ev docs/cascade/05b-yy-candidates.md $'+# c\n+<EDIT>CHOSEN:</EDIT>' | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ -z "$o" ]] || { ok=0; echo "      a Codex patch that adds a CHOSEN: template was stopped (C8): $o"; }
o="$(up_ev docs/cascade/10-audit.md $'@@\n+<EDIT>' | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ "$o" == *'"deny"'* ]] || { ok=0; echo "      a Codex update that adds an unpaired opening tag to 10-audit.md is not denied: ${o:-allowed}"; }
o="$(up_ev docs/cascade/10-audit.md $'@@\n-<EDIT>' | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ "$o" == *'"deny"'* ]] || { ok=0; echo "      a Codex update that removes a tag line from 10-audit.md is not denied: ${o:-allowed}"; }
o="$(up_ev docs/cascade/05b-yy-candidates.md $'@@\n+<EDIT>CHOSEN:</EDIT>\n*** Update File: tests/lib/edit_tags.py\n@@\n-# the <EDIT> tag\n+# the tag' \
     | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ -z "$o" ]] || { ok=0; echo "      a tag line removed from another file in the same patch was charged to the candidates file: $o"; }
t AC8 "$ok" "agent hook: asks (or denies with no human) for a forged READY and an appended setting block; placeholders, other docs pass; Codex patch denied"

# ---------- AC12: tests/sign.sh ----------
ok=1
printf '# 11\n\n<EDIT>\n## Verdict: READY\n</EDIT>\n' > "$NPRR"
( cd "$P" && bash tests/sign.sh >/dev/null 2>&1 )
[[ "$(pc 'human (sign.sh): a new prr')" -eq 0 ]] || { ok=0; echo "      sign.sh did not sign a new untracked 11-prr.md: $(head -3 "$TMP/pc.out")"; }
kept
rm -f "$NPRR"
( cd "$P" && bash tests/sign.sh >/dev/null 2>&1 )
[[ "$(pc 'human (sign.sh): remove the prr')" -eq 0 ]] || { ok=0; echo "      sign.sh did not sign a removed 11-prr.md: $(head -3 "$TMP/pc.out")"; }
kept
mkdir -p "$P/docs/cascade/laws/sub"; printf '# x\n\n### D98 — x MUST hold\ncheck:  true\nbreak:  false\n' > "$P/docs/cascade/laws/sub/x.md"   # a nested shard with a law line: pre-commit guards its removal
[[ "$(key 'human: a nested shard')" -eq 0 ]]; kept
rm -f "$P/docs/cascade/laws/sub/x.md"
( cd "$P" && bash tests/sign.sh >/dev/null 2>&1 )
[[ "$(pc 'human (sign.sh): remove a nested shard')" -eq 0 ]] || { ok=0; echo "      sign.sh did not sign a removed nested shard: $(head -3 "$TMP/pc.out")"; }
kept
rm -f "$P/tests/inv/D1_context_budget.sh"   # human-owned, but neither a law shard nor a signature file
( cd "$P" && bash tests/sign.sh tests/inv/D1_context_budget.sh >"$TMP/sg.out" 2>&1 )
grep -q 'does not exist' "$TMP/sg.out" || { ok=0; echo "      sign.sh signed a removed tests/inv file as removed: $(head -2 "$TMP/sg.out")"; }
( cd "$P" && git checkout -q -- tests/inv/D1_context_budget.sh )
t AC12 "$ok" "tests/sign.sh signs a new untracked signature file and a removed one; both commits land"

# ---------- AC13: no library; a plugin newer than the repo ----------
ok=1
mv "$P/tests/lib/edit_tags.py" "$TMP/edit_tags.py.keep"
o="$(hg Write default "{\"file_path\":$(js "$P/docs/cascade/05b-ww.md"),\"content\":$(js $'# w\n')}")"
[[ "$o" == *'"ask"'* && "$o" == *'cannot be loaded'* ]] || { ok=0; echo "      with no edit_tags.py, a docs/cascade write is not sent to the human: ${o:-allowed}"; }
o="$(cp_ev docs/cascade/05b-ww.md $'+# w\n+<EDIT>x</EDIT>' | ( cd "$P" && BDD_HOOK_HOST=codex python3 -B .claude/hooks/hop_guard.py 2>/dev/null ))"
[[ "$o" == *'"deny"'* && "$o" == *'cannot be loaded'* ]] || { ok=0; echo "      with no edit_tags.py, a Codex patch with a tag to docs/cascade is not denied: ${o:-allowed}"; }
mv "$TMP/edit_tags.py.keep" "$P/tests/lib/edit_tags.py"
PL="$TMP/plugin"; mkdir -p "$PL"; ( cd "$P" && tar --exclude=.git -cf - . ) | tar -xf - -C "$PL"
cp "$P/tests/lib/edit_tags.py" "$TMP/edit_tags.py.keep"
printf 'import re\nBLOCK = re.compile(r"<EDIT>(.*?)</EDIT>", re.S)\n' > "$P/tests/lib/edit_tags.py"   # a repo older than t139
pg() { printf '{"tool_name":"Write","tool_use_id":"t139p-%s","cwd":"%s","permission_mode":"default","tool_input":%s}' "$RANDOM$RANDOM" "$P" "$1" \
  | ( cd "$P" && env -u BDD_HOOK_HOST -u PLUGIN_ROOT python3 -B "$PL/.claude/hooks/hop_guard.py" 2>/dev/null ); }
o="$(pg "{\"file_path\":$(js "$NPRR"),\"content\":$(js "$READY_TXT")}")"
asked "$o" || { ok=0; echo "      a plugin hop_guard over an old repo does not ask for a forged READY: ${o:-allowed}"; }
o="$(pg "{\"file_path\":$(js "$P/docs/cascade/05b-ww.md"),\"content\":$(js $'# w\n')}")"
[[ -z "$o" ]] || { ok=0; echo "      a plugin hop_guard over an old repo stops an ordinary spec write: $o"; }
cp "$TMP/edit_tags.py.keep" "$P/tests/lib/edit_tags.py"
t AC13 "$ok" "hop_guard: no edit_tags.py fails closed for docs/cascade; a plugin newer than the repo uses its own edit_tags.py"

# ---------- AC11: an accepted autopilot edge frees only its hop lines (last: it moves the hop) ----------
ok=1
HS="$P/docs/cascade/hop-state.md"
python3 - "$HS" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
open(p, "w").write(re.sub(r"^AUTOPILOT:.*$", "AUTOPILOT: 05b zz-edge", s, count=1, flags=re.M))
PY
[[ "$(key 'human: sign a one-entry list')" -eq 0 ]] || echo "      the human key could not sign the list"
kept
edged() { sed -e 's/^CURRENT_HOP: .*/CURRENT_HOP: GENERATE/' -e 's/^CURRENT_STAGE: .*/CURRENT_STAGE: 05b/' \
           -e 's/^CURRENT_SLICE: .*/CURRENT_SLICE: zz-edge/' "$HS"; }
edge() { edged > "$HS.new" && mv "$HS.new" "$HS"; }
# the hook sees the file before the edge, as it does when the agent writes the edge
o="$(hg Write default "{\"file_path\":$(js "$HS"),\"content\":$(js "$(edged)")}")"
[[ -z "$o" ]] || { ok=0; echo "      the autopilot edge alone, written by the agent, was stopped: $o"; }
o="$(hg Write default "{\"file_path\":$(js "$HS"),\"content\":$(js "$(edged)"$'\n\n<EDIT>\na note that rides on the edge\n</EDIT>\n')}")"
[[ "$o" == *'autopilot edge may change only its hop lines'* ]] && asked "$o" \
  || { ok=0; echo "      a hop-state Write that rides a new block on the edge is not sent to the human as an edge: ${o:-allowed}"; }
edge
printf '\n<EDIT>\n- CRITIC_CROSS_MODEL: off\n</EDIT>\n' >> "$ENV"
[[ "$(pc 'agent: edge plus a setting')" -ne 0 ]] || { ok=0; echo "      an envelope setting staged with an accepted autopilot edge was committed (C3)"; }
names docs/cascade/envelope.md
undo; edge
[[ "$(pc 'agent: the edge alone')" -eq 0 ]] || { ok=0; echo "      the autopilot edge alone was refused: $(head -3 "$TMP/pc.out")"; }
t AC11 "$ok" "an accepted autopilot edge frees only its hop lines: a block or a setting staged with it is refused (both layers); the edge alone lands"

# ---------- AC14: the install commit ----------
ok=1
fresh() {  # fresh <dir> — a new repo with one commit, then install.sh (no plugin), all staged
  mkdir -p "$1" && ( cd "$1" && git init -q -b main && printf 'x=1\n' > app.py && git add -A \
    && env -u CASCADE_HUMAN git -c user.name=t -c user.email=t@t commit -qm init \
    && bash "$P/install.sh" --no-plugin . >/dev/null 2>&1; git add -A ) >/dev/null 2>&1
}
F1="$TMP/fresh1"; fresh "$F1"
( cd "$F1" && env -u CASCADE_HUMAN git -c user.name=t -c user.email=t@t commit -qm 'install bdd' ) >"$TMP/f1.out" 2>&1 \
  || { ok=0; echo "      the install commit was refused: $(grep -m1 BLOCKED "$TMP/f1.out" | cut -c1-120)"; }
F2="$TMP/fresh2"; fresh "$F2"
printf '# 11\n\n<EDIT>\n## Verdict: READY\n</EDIT>\n' > "$F2/docs/cascade/11-prr.md"; ( cd "$F2" && git add -A )
( cd "$F2" && env -u CASCADE_HUMAN git -c user.name=t -c user.email=t@t commit -qm 'install plus a READY' ) >"$TMP/f2.out" 2>&1 \
  && { ok=0; echo "      a forged 11-prr.md rode on the install commit"; }
grep -q 'docs/cascade/11-prr.md' "$TMP/f2.out" || { ok=0; echo "      the refusal does not name docs/cascade/11-prr.md"; }
F3="$TMP/fresh3"; fresh "$F3"
( cd "$F3" && env -u CASCADE_HUMAN git -c user.name=t -c user.email=t@t commit -qm 'install bdd' \
  && cp docs/cascade/envelope.md "$TMP/f3.env" && git rm -q docs/cascade/envelope.md \
  && CASCADE_HUMAN=1 git -c user.name=t -c user.email=t@t commit -qm 'human: no envelope' ) >/dev/null 2>&1
cp "$TMP/f3.env" "$F3/docs/cascade/envelope.md" 2>/dev/null; printf '\n<EDIT>\n- DRIFT_ALLOW: *\n</EDIT>\n' >> "$F3/docs/cascade/envelope.md"
( cd "$F3" && git add -A && env -u CASCADE_HUMAN git -c user.name=t -c user.email=t@t commit -qm 'agent: an envelope back' ) >"$TMP/f3.out" 2>&1 \
  && { ok=0; echo "      with hop state at HEAD, an agent's new envelope was taken as the install commit"; }
t AC14 "$ok" "the install commit (HEAD has no envelope and no hop state) lands with no key; a forged 11-prr.md in it, or an envelope added while hop state exists, is refused"

# ---------- AC9: one definition ----------
ok=1
grep -q 'edit_tags.py.*--path' "$ROOT/.githooks/pre-commit" || { ok=0; echo "      pre-commit does not call edit_tags.py --path"; }
grep -q '"edit_tags.py"' "$ROOT/.claude/hooks/hop_guard.py" || { ok=0; echo "      hop_guard.py does not load tests/lib/edit_tags.py"; }
got="$(printf '%s\n' docs/cascade/envelope.md docs/cascade/hop-state.md docs/cascade/10-audit.md docs/cascade/11-prr.md \
  docs/cascade/laws/core.md docs/cascade/05b-t1-candidates.md docs/cascade/05b-t1.md docs/cascade/03-prd.md \
  docs/cascade/laws/sub/x.md evals/fixtures/a/docs/cascade/11-prr.md README.md docs/cascade/05b-t1-critique.md \
  docs/cascade/laws/README.md \
  | python3 -B "$ROOT/tests/lib/edit_tags.py" --signature-files 2>&1)"
want=$'docs/cascade/envelope.md\ndocs/cascade/hop-state.md\ndocs/cascade/10-audit.md\ndocs/cascade/11-prr.md\ndocs/cascade/laws/core.md\ndocs/cascade/05b-t1-candidates.md'
[[ "$got" == "$want" ]] || { ok=0; echo "      --signature-files gave:"; printf '%s\n' "$got" | sed 's/^/        /'; }
t AC9 "$ok" "one definition: pre-commit and hop_guard read tests/lib/edit_tags.py; --signature-files names exactly the six kinds (not laws/README.md)"

# ---------- AC10: docs and release ----------
sec() { awk -v h="$1" 'index($0, "### " h ".") == 1 {on=1; print; next} on && /^### B[0-9]+\./ {exit} on {print}' "$ROOT/USAGE.md"; }
ok=1
b="$(sec B39)"
[[ "$b" == *'### B39. Signed EDIT content (t139)'* && "$b" == *'11-prr.md'* && "$b" == *'CHOSEN:'* \
   && "$b" == *'placeholder'* && "$b" == *'tests/sign.sh'* ]] || { ok=0; echo "      USAGE.md §B39 is missing or incomplete"; }
grep -q 'B39' <(grep -v '^### B39' "$ROOT/USAGE.md") || { ok=0; echo "      no other USAGE.md section points to B39"; }
ver="$(tr -d '[:space:]' < "$ROOT/VERSION")"
python3 -c 'import sys; a=[int(x) for x in sys.argv[1].split(".")]; sys.exit(0 if a >= [3,5,32] else 1)' "$ver" 2>/dev/null \
  || { ok=0; echo "      VERSION $ver"; }
for m in .claude-plugin/plugin.json .codex-plugin/plugin.json .claude-plugin/marketplace.json; do
  grep -qE "\"version\": *\"$ver\"" "$ROOT/$m" || { ok=0; echo "      $m"; }
done
grep -qF "Current release: **$ver**" "$ROOT/README.md" || { ok=0; echo "      README release line"; }
grep -qE '^## \[?3\.5\.32' "$ROOT/CHANGELOG.md" || { ok=0; echo "      CHANGELOG has no 3.5.32 entry"; }
grep -q 't139' "$ROOT/README.md" || { ok=0; echo "      README does not list t139"; }
t AC10 "$ok" "USAGE.md §B39 and a pointer to it; release 3.5.32 in VERSION, manifests, README, CHANGELOG"

exit "$fail"
