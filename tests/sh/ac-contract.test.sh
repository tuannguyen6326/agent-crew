#!/usr/bin/env bash
# ac-contract.test.sh - the DELIVERY-CONTRACT token group on a backlog row
# (delivery-contract-on-the-row): parsed by the ONE shared line parser
# (src/backlog.ts's contract field), judged by the ONE value judge
# (src/lib.ts contractLint, unit-tested in tests/ts/lib.test.ts), displayed -
# never enforced - by ac-ready.sh.
#
# Covers:
#   - EXTRACTION: the all-tokens-keyed discriminator against every existing
#     group class on a real-shaped row (provenance prose tag, [EPIC], [@held],
#     backtick-quoted mention, a group outside the leading run);
#   - ac-ready: the contract rides the READY line as INFORMATION, an invalid
#     token WARNs but never stops the row, and a contract-less ledger renders
#     byte-identically to before the feature (additive grammar).

# Fail-closed sourcing: unsourced (suite run outside tests/sh/), errexit is never
# armed and $AC_HOME is the operator's REAL fleet home - abort instead.
. "$(dirname "$0")/helpers.sh" \
  || { printf 'run this suite from tests/sh/ (helpers.sh not found)\n' >&2; exit 1; }

# shellcheck source=../../bin/ac-lib.sh
. "$BIN/ac-lib.sh"

make_home

contract_of() {  # contract_of <line> -> f["contract"]
  printf '%s\n' "$1" >"$TMP/line.md"
  awk "$AC_DONELINE_AWK"'{ ac_doneline($0, o); print o["contract"] }' "$TMP/line.md"
}
field_of() {  # field_of <line> <field>
  printf '%s\n' "$1" >"$TMP/line.md"
  awk -v fld="$2" "$AC_DONELINE_AWK"'{ ac_doneline($0, o); print o[fld] }' "$TMP/line.md"
}

# --- extraction: the discriminator ------------------------------------------

line='- [ ] my-task [src:cap flow:direct mode:local-only rev:no qa:no] - do a thing (repo: x, since 2026-08-10)'
assert_eq "$(contract_of "$line")" "src:cap flow:direct mode:local-only rev:no qa:no" \
  "a leading-run all-kv group is the contract, returned as bare content"
assert_eq "$(field_of "$line" id)" "my-task" "the id is untouched beside it"

# Coexistence: provenance prose tag + contract + [@held], all in the leading
# run - each class keeps its own field.
line='- [ ] t2 [src:chief flow:staged mode:crew-ship rev:yes qa:yes] [@held] [CAPTAIN-ORDERED 2026-08-10 the full receipt prose] - body (repo: x)'
assert_eq "$(contract_of "$line")" "src:chief flow:staged mode:crew-ship rev:yes qa:yes" \
  "the contract coexists with a captain hold and a prose provenance tag"
assert_eq "$(field_of "$line" hold)" "1" "[@held] beside a contract still holds"

# [EPIC] at its fixed position + contract after it.
line='- [ ] ep1 [EPIC] [src:cap flow:staged mode:crew-ship rev:yes qa:no] - an epic stories: a,b (repo: x)'
assert_eq "$(field_of "$line" terminal)" "epic" "[EPIC] keeps its rp[2] semantics"
assert_eq "$(contract_of "$line")" "src:cap flow:staged mode:crew-ship rev:yes qa:no" \
  "... and the contract is still found behind it"

# A prose tag with kv-LOOKING pieces mixed with words is NOT a contract.
line='- [ ] t3 [MONITOR 2026-08-08 src:cap relayed by the chief] - body (repo: x)'
assert_eq "$(contract_of "$line")" "" "a prose tag containing a kv-shaped word is not all-kv - skipped"

# An unknown key disqualifies the whole group (closed key set).
line='- [ ] t4 [src:cap speed:fast] - body (repo: x)'
assert_eq "$(contract_of "$line")" "" "an unknown key disqualifies the group - the key set is closed"

# Outside the leading run: never the contract (position decides authority).
line='- [ ] t5 - prose then [src:cap flow:direct mode:local-only rev:no qa:no] later (repo: x)'
assert_eq "$(contract_of "$line")" "" "a contract-shaped group outside the leading run carries no authority"

# Backtick-quoted: a documentation mention, exactly as for hold.
line='- [ ] t6 `[src:cap flow:direct]` - a doc row QUOTING the grammar (repo: x)'
assert_eq "$(contract_of "$line")" "" "a backtick-quoted group is a mention, never a token"

# First one wins.
line='- [ ] t7 [src:cap flow:direct] [src:chief flow:staged] - body (repo: x)'
assert_eq "$(contract_of "$line")" "src:cap flow:direct" "the FIRST leading-run contract group wins"

# --- ac-ready: information, never a gate --------------------------------------

backlog="$AC_HOME/records/backlog.md"
cat >"$backlog" <<'EOF'
## In flight

## Queued
- [ ] plain-row - no contract at all (repo: x)
- [ ] tokened-row [src:cap flow:direct mode:local-only rev:no qa:no] - a clean contract (repo: x)
- [ ] bad-row [src:cap flow:staged mode:crew-ship rev:no qa:no] - contradicts the law (repo: x)
- [ ] sdlc-row [src:cap flow:sdlc mode:crew-ship rev:yes qa:no] - the sdlc flow is a valid pin (repo: x)
- [ ] sdlc-bad [src:cap flow:sdlc mode:local-only rev:no qa:no] - sdlc review is mandatory (repo: x)

## Done
EOF
out="$("$BIN/ac-ready.sh")"
assert_contains "$out" "READY  plain-row" "a contract-less row schedules exactly as before - additive grammar"
assert_contains "$out" "READY  tokened-row [src:cap flow:direct mode:local-only rev:no qa:no]" \
  "the contract rides the READY line as information"
assert_contains "$out" "READY  bad-row" \
  "an INVALID contract never stops the row - display and lint, enforcement is ac-brief's"
assert_contains "$out" "WARN   bad-row contract: flow:staged with rev:no" \
  "... but its violation is named beside the report"
assert_contains "$out" "WARN   bad-row contract: mode:crew-ship with rev:no" \
  "... every violation, not just the first"
case "$out" in
  *"WARN   tokened-row"*) fail "a clean contract draws no WARN" ;;
esac
assert_contains "$out" "READY  sdlc-row [src:cap flow:sdlc mode:crew-ship rev:yes qa:no]" \
  "flow:sdlc is a valid flow value - the SDLC flow rides the same contract grammar"
case "$out" in
  *"WARN   sdlc-row"*) fail "a clean sdlc contract draws no WARN" ;;
esac
assert_contains "$out" "WARN   sdlc-bad contract: flow:sdlc with rev:no" \
  "sdlc review is mandatory, like staged"

# A TAB may join contract tokens (src/backlog.ts). When the scheduler's snapshot
# was TAB-separated, a raw TAB shifted every later column, so the row read as
# a domain row, left `queued`, and went unlinted past the TAB.
perl -0777 -pi -e 's/(## Queued\n)/$1- [ ] tab-row [src:cap\tqa:maybe] - a TAB-joined contract (repo: x)\n/' "$backlog"
out="$("$BIN/ac-ready.sh")"
assert_contains "$out" "READY  tab-row [src:cap qa:maybe]"$'\n' \
  "a TAB-joined contract rides the READY line whole, with no domain note"
assert_contains "$out" "WARN   tab-row contract: qa:maybe invalid" "... and is linted past the TAB"
assert_contains "$("$BIN/ac-ready.sh" queued)" "tab-row" "... and is offered by queued like any plain row"

# --- THE ESCALATION GATE (ac-brief.sh) ---------------------------------------
# The rule: a mode that takes time (staged, crew-ship, qa, code-reviewer)
# needs the captain's confirmation, and the ask states why it is chosen -
# and a mode the ledger row already pins needs no ask.
# Cheap-path autonomy is the counter-invariant: direct/local-only/rev:no/qa:no
# must scaffold with no authority at all.

mkdir -p "$AC_HOME/projects/gproj" "$AC_HOME/records"
git init -q -b main "$AC_HOME/projects/gproj" 2>/dev/null || true
printf -- '- gproj - a gate fixture project (added 2026-08-10)\n' >"$AC_HOME/records/projects.md"

cat >"$backlog" <<'EOF'
## In flight

## Queued
- [ ] g-pinned [src:cap flow:staged mode:crew-ship rev:yes qa:yes] - fully pinned by the captain (repo: gproj)
- [ ] g-cheap - no contract at all (repo: gproj)
- [ ] g-bare - no contract either (repo: gproj)
- [ ] g-pinned-mode [src:cap mode:local-only] - mode pinned local (repo: gproj)
- [ ] g-sdlc [src:cap flow:sdlc mode:crew-ship rev:yes qa:no] - the sdlc flow, pinned by the captain (repo: gproj)
- [ ] g-sdlc2 [src:cap flow:sdlc mode:local-only rev:yes qa:no] - the sdlc flow on a cheap mode (repo: gproj)

## Done
EOF

# G1: the CHEAP path stays autonomous - no pin, no declaration, scaffolds.
"$BIN/ac-brief.sh" g-cheap gproj --mode local-only >/dev/null \
  || fail "G1: direct+local-only+rev:no+qa:no must scaffold with no authority - cheap autonomy is the other half of the rule"

# G2: unpinned crew-ship REFUSES, and the refusal carries the ask contract:
# the reason requirement, both remedies, and that nothing was written.
out="$("$BIN/ac-brief.sh" g-bare gproj --mode crew-ship --review yes 2>&1)" \
  && fail "G2: unpinned crew-ship must refuse"
assert_contains "$out" "mode:crew-ship" "G2: names WHICH mode needs confirming"
assert_contains "$out" "REASON" "G2: the ask must carry the reason (đưa ra lý do)"
assert_contains "$out" "PIN the answer" "G2: names the durable remedy"
assert_contains "$out" "--captain-requested" "G2: and the per-call remedy"
assert_no_file "$AC_HOME/data/g-bare/brief.md" "G2: a refused escalation scaffolds nothing"

# G3: unpinned staged refuses the same way.
out="$("$BIN/ac-brief.sh" g-bare-spec gproj --mode local-only --stage spec 2>&1)" \
  && fail "G3: unpinned staged must refuse"
assert_contains "$out" "flow:staged" "G3: names the staged escalation"

# G4: the ROW PIN is pre-consent - the fully pinned row scaffolds a staged
# crew-ship brief with no per-call declaration at all.
"$BIN/ac-brief.sh" g-pinned gproj --stage implement >/dev/null \
  || fail "G4: a pinned row must scaffold without asking - đã define trong backlog thì không cần hỏi"
assert_contains "$(cat "$AC_HOME/data/g-pinned/implement/brief.md")" "Mode: crew-ship" \
  "G4: the pinned mode reaches the brief"

# G4b: a flow:sdlc pin is pre-consent for the SAME stage machinery - the SDLC
# flow runs the design and execution stages, so its pin authorizes them the way
# flow:staged does, and the design brief resolves the pin through its family row.
"$BIN/ac-brief.sh" g-sdlc-design gproj --stage design >/dev/null \
  || fail "G4b: a flow:sdlc pin must scaffold a design brief without asking"
assert_contains "$(cat "$AC_HOME/data/g-sdlc/design/brief.md")" "Review: yes" \
  "G4b: the sdlc design brief carries the mandatory review"
"$BIN/ac-brief.sh" g-sdlc gproj --stage implement >/dev/null \
  || fail "G4b: a flow:sdlc pin must scaffold the execution brief without asking"
sdlcd="$(cat "$AC_HOME/data/g-sdlc/design/brief.md")"
sdlci="$(cat "$AC_HOME/data/g-sdlc/implement/brief.md")"
assert_contains "$sdlcd" "Flow: sdlc" "G4b: the design brief states the flow the sdlc skill routes on"
assert_contains "$sdlci" "Flow: sdlc" "G4b: the execution brief states it too"
assert_contains "$sdlcd" "## SDLC artifact chain" "G4b: the design brief carries the artifact-chain block"
assert_contains "$sdlcd" "docs/sdlc-flow.md" "G4b: ... naming the flow contract"
assert_contains "$sdlcd" "Beside each" "G4b: ... and tells the design crewmate to write artifacts beside its reports"
assert_contains "$sdlci" "## SDLC artifact chain" "G4b: the execution brief carries the artifact-chain block"
assert_contains "$sdlci" "one commit per artifact" "G4b: ... binding the chain-before-code commit order"
assert_contains "$sdlci" "\`sdlc\` skill seeded in this worktree" "G4b: ... pointing at the seeded skill by name, never by a harness path"
assert_contains "$sdlci" "sha256" "G4b: ... and binding each artifact to its accepted report's digest"
assert_contains "$sdlci" "adds a dated \`## Departures from plan\` line in the same commit" "G4b: ... and a departure both updates the plan and logs itself"
assert_contains "$sdlcd" "## Artifacts" "G4b: the design brief asks for the artifact digest list the gate binds"
for b in "$sdlcd" "$sdlci"; do
  assert_contains "$b" "references/layout.md" "G4b: every sdlc brief resolves its paths through the skill's layout reference"
  case "$b" in
    *"docs/features"*) fail "G4b: an sdlc brief hardcodes no layout path - the layout reference owns them" ;;
    *"$AC_HOME/sdlc.md"*) fail "G4b: a fleet with no sdlc.md is pointed at none" ;;
  esac
done
# G4c: the sdlc review obligation rides the ROW, not the call's layout flags -
# the unsuffixed execution brief scaffolds with no --stage, and a cheap mode
# must still carry Review: yes and the chain block.
# A fleet that keeps its own sdlc.md has it named in the brief, so its layout
# keys win over the skill's defaults.
printf '# SDLC (fleet)\n\n## Layout\n\n- change: <record>-<slug>\n' >"$AC_HOME/sdlc.md"
"$BIN/ac-brief.sh" g-sdlc2 gproj >/dev/null \
  || fail "G4c: a flow:sdlc pin must scaffold the default execution brief without asking"
rm -f "$AC_HOME/sdlc.md"
sdlc2="$(cat "$AC_HOME/data/g-sdlc2/brief.md")"
assert_contains "$sdlc2" "\`$AC_HOME/sdlc.md\`" "G4c: a fleet's sdlc.md is named in the brief by its absolute path"
assert_contains "$sdlc2" "Flow: sdlc" "G4c: the default execution brief states the flow"
assert_contains "$sdlc2" "Review: yes" "G4c: ... and the mandatory review, with no --stage and a cheap mode"
assert_contains "$sdlc2" "## SDLC artifact chain" "G4c: ... and the chain block"
out="$("$BIN/ac-brief.sh" g-sdlc2-r2 gproj --review no 2>&1)" && fail "G4c: --review no on an sdlc row must refuse"
assert_contains "$out" "sdlc flow requires review=yes" "G4c: the refusal names the sdlc obligation"
case "$(cat "$AC_HOME/data/g-pinned/implement/brief.md")" in
  *"Flow:"*|*"SDLC artifact chain"*) fail "G4b: a staged row scaffolds no Flow line and no SDLC block" ;;
esac

# G5: --captain-requested is the per-call authority for the same escalations.
"$BIN/ac-brief.sh" g-bare gproj --mode crew-ship --review yes \
  --captain-requested 'captain: ship this one through the pipeline' \
  --reason 'behavioral surface: the change rewrites the merge gate' >/dev/null \
  || fail "G5: a declared captain word must authorize the escalation"
# The ref rides the Review line only on the OPTIONAL-raise path; a crew-ship
# review is mandatory, so the brief records the mode and the obligation - the
# declaration's job here was passing the gate, which the scaffold existing proves.
assert_contains "$(cat "$AC_HOME/data/g-bare/brief.md")" "Mode: crew-ship" \
  "G5: the authorized crew-ship brief scaffolds with its mode"
assert_contains "$(cat "$AC_HOME/data/g-bare/brief.md")" "Review: yes" \
  "G5: ... and its mandatory review obligation"

# G6: a --mode CONTRADICTING the row's pin refuses - the pin is the captain's
# recorded word, and a chief flag may not silently override it.
out="$("$BIN/ac-brief.sh" g-pinned-mode gproj --mode crew-ship --review yes \
  --captain-requested 'x' 2>&1)" && fail "G6: a flag contradicting the pin must refuse"
assert_contains "$out" "contradicts the row's pinned mode" "G6: the refusal names the contradiction"

# G6b: a ledger the parser could not read is never an unpinned row. The stub
# bun fails whole-ledger parse number $STUB_FAIL_AT (every one when unset).
failbun="$TMP/failbun"
mkdir -p "$failbun"
cat >"$failbun/bun" <<EOF
#!/bin/sh
if [ "\$4" = fields ] && [ "\$5" != --get ]; then
  n=\$(( \$(cat "$TMP/parses" 2>/dev/null || echo 0) + 1 )); echo "\$n" >"$TMP/parses"
  [ -z "\${STUB_FAIL_AT:-}" ] || [ "\$n" = "\$STUB_FAIL_AT" ] && exit 1
fi
exec "$(command -v bun)" "\$@"
EOF
chmod +x "$failbun/bun"
rc=0; (export PATH="$failbun:$PATH"; ac_row_contract_for_id g-pinned-mode "$backlog" >/dev/null 2>&1) || rc=$?
assert_eq "$rc" "2" "G6b: ac_row_contract_for_id on a ledger it could not read"
rm -f "$TMP/parses"
# src/brief.ts reads the ledger once, in-process, so no parser child can fail
# under it: a mode-000 ledger is the ledger it could not read (skipped under
# root, which reads it). That one read is the mode read, so the escalation
# gate's later read of the same ledger cannot fail on its own.
if [ "$(id -u)" != 0 ]; then
  chmod 000 "$backlog"
  out="$("$BIN/ac-brief.sh" g-pinned-mode gproj --mode crew-ship --review yes \
    --captain-requested 'x' --reason 'r' 2>&1)" && fail "G6b: a pin the parser could not read must refuse, never scaffold"
  assert_contains "$out" "cannot read the ledger $backlog for the delivery contract of g-pinned-mode" \
    "G6b: the mode-pin read names the ledger it could not read"
  assert_no_file "$AC_HOME/data/g-pinned-mode/brief.md" "G6b: nothing scaffolded"
  out="$("$BIN/ac-brief.sh" g-norow gproj --mode local-only 2>&1)" \
    && fail "G6b: an id with no row on a ledger it could not read must refuse, never scaffold as unpinned"
  assert_contains "$out" "cannot read the ledger $backlog for the delivery contract of g-norow" \
    "G6b: the no-row id's refusal names the ledger it could not read"
  assert_no_file "$AC_HOME/data/g-norow/brief.md" "G6b: nothing scaffolded for the no-row id"
  chmod 644 "$backlog"
fi

# G6c: an id that reads as a number is still matched byte for byte - awk's ==
# compares two numeric-looking strings as numbers, so row 01 answered for 1.
num="$TMP/num-ledger.md"
printf -- '- [ ] 01 [src:cap mode:crew-ship] - another row (repo: x)\n- [ ] 1 [src:cap mode:local-only] - the row (repo: x)\n' >"$num"
assert_eq "$(ac_row_contract_for_id 1 "$num")" "src:cap mode:local-only" \
  "G6c: the exact-row lookup never takes row 01's contract for id 1"
printf -- '- [ ] 01 [src:cap mode:crew-ship] - another row (repo: x)\n- [ ] 1 - the family row, no pin (repo: x)\n' >"$num"
assert_eq "$(ac_row_contract_for_id 1-spec "$num")" "" \
  "G6c: the family-row lookup never takes row 01's contract for family 1"

# G6d: a TAB may join a pin's tokens (src/backlog.ts); the mode and rev pin
# reads split on spaces only, so a TAB-joined pin went unread.
printf -- '- [ ] g-tabmode [src:cap\tmode:local-only] - x (repo: gproj)\n- [ ] g-tabrev [src:cap\trev:yes] - x (repo: gproj)\n' \
  >>"$backlog"
out="$("$BIN/ac-brief.sh" g-tabmode gproj --mode crew-ship --review yes \
  --captain-requested 'x' --reason 'r' 2>&1)" && fail "G6d: a flag contradicting a TAB-joined pin must refuse"
assert_contains "$out" "contradicts the row's pinned mode" "G6d: a TAB-joined mode pin is read"
"$BIN/ac-brief.sh" g-tabrev gproj --mode local-only --review yes >/dev/null \
  || fail "G6d: a TAB-joined rev:yes pin must authorize the raise"

# G7: mode has NO registry default any more - unspecified refuses, naming both
# the flag and the pin path.
out="$("$BIN/ac-brief.sh" g-nomode gproj 2>&1)" && fail "G7: unspecified mode must refuse"
assert_contains "$out" "mode unspecified" "G7: the refusal says what is missing"
assert_contains "$out" "no registry default" "G7: ... and that the registry rung is gone by captain order"

# G8: a SCOUT resolves no mode and passes no gate - report-only work spends
# nothing.
"$BIN/ac-brief.sh" g-scout gproj --scout >/dev/null \
  || fail "G8: a scout brief needs no mode and no authority"

# G9: ac-spawn READS the brief's Mode record and refuses a contradicting
# flag - two resolvers for one decision is how the brief said local-only
# while spawn re-derived crew-ship from the retired registry fallback.
"$BIN/ac-brief.sh" g-spawncheck gproj --mode local-only >/dev/null
out="$("$BIN/ac-spawn.sh" g-spawncheck "$AC_HOME/projects/gproj" --harness fake --mode direct-pr 2>&1)" \
  && fail "G9: a spawn flag contradicting the brief's Mode must refuse"
assert_contains "$out" "contradicts the brief's recorded Mode" "G9: the refusal names the record"

# G11: the declared path must carry the chief's STATED REASON (why a
# time-costly mode is chosen) - required WITH
# --captain-requested, recorded on the brief's Escalation: line; a row pin
# needs none (no ask happened - the pin is the captain's own act), and an
# idle --reason documents an ask that never happened.
out="$("$BIN/ac-brief.sh" g-noreason gproj --mode crew-ship \
  --captain-requested 'captain: pipeline please' 2>&1)" \
  && fail "G11: a declared escalation without --reason must refuse"
assert_contains "$out" "--reason" "G11: the refusal names the missing reason"
[ ! -e "$AC_HOME/data/g-noreason" ] || fail "G11: nothing scaffolded on the refusal"
"$BIN/ac-brief.sh" g-reason gproj --mode crew-ship \
  --captain-requested 'captain: pipeline please' \
  --reason 'financial surface: the change moves settlement math' >/dev/null \
  || fail "G11: authority + reason together must pass"
assert_contains "$(cat "$AC_HOME/data/g-reason/brief.md")" \
  "Escalation: mode:crew-ship rev:yes - captain-requested: captain: pipeline please - reason: financial surface: the change moves settlement math" \
  "G11: the brief records what was spent, on whose word, and why"
out="$("$BIN/ac-brief.sh" g-idlereason gproj --mode local-only \
  --reason 'no ask happened' 2>&1)" \
  && fail "G11: --reason without --captain-requested must refuse"
assert_contains "$out" "ask that never happened" "G11: the idle-reason refusal names its ground"
# G10: pins live on the FAMILY row - a staged call's id is <family>-<stage>,
# and the gate must resolve the family's contract for it (the live demo
# caught the exact-id-only lookup reading a pinned family as unpinned; the
# G-fixture rows had masked it by pinning stage ids directly).
printf -- '- [ ] g-fampin [src:cap flow:staged mode:crew-ship rev:yes qa:no] - family-pinned staged work (repo: gproj)\n' \
  >>"$AC_HOME/records/backlog.md"
"$BIN/ac-brief.sh" g-fampin-spec gproj --stage spec >/dev/null \
  || fail "G10: the family row's pin must authorize the stage call (nothing re-asked)"
"$BIN/ac-brief.sh" g-fampin gproj --stage implement >/dev/null \
  || fail "G10: the family pin authorizes the implement stage too"
assert_contains "$(cat "$AC_HOME/data/g-fampin/implement/brief.md")" "Mode: crew-ship" \
  "G10: the recorded mode comes from the family pin"
assert_contains "$(cat "$AC_HOME/data/g-fampin/implement/brief.md")" "Review: yes" \
  "G10: staged review rides the pin's authority"

# ...and the pin needs NO --reason either (G11's counterpart): no ask
# happened - the pin is the captain's own act, the row is its record.
"$BIN/ac-brief.sh" g-fampin-arch gproj --stage architecture >/dev/null \
  || fail "G10: a pinned row scaffolds with neither declaration nor reason"

# --- differential: the TS twin extracts byte-identically ----------------------
# dashboard/lib.ts parseBacklogLine().contract is the browser-side twin of
# AC_DONELINE_AWK's f["contract"] - one grammar, two hosts. Drive BOTH parsers
# over the same fixture lines and demand byte-identical answers through the awk
# binding the sites use; every field the twin shares is held by the backlog
# twin differential in dashboard/app.test.ts. Skips cleanly when bun is absent
# (house style: a missing tool never reads as a failure - tests/sh/dashboard.test.sh).
if command -v bun >/dev/null 2>&1; then
  diff_lines="$AC_HOME/contract-diff-lines.txt"
  cat >"$diff_lines" <<'LINES'
- [ ] t1 [src:cap flow:direct mode:local-only rev:no qa:no] - do it (repo: alpha)
- [ ] t2 [EPIC 3 stories] [src:cap] - x
- [ ] t3 [@held] [mode:direct-pr] - x
- [ ] t4 [CAPTAIN-ORDERED 2026-07-30] - x
- [ ] t5 - text mentions [mode:local-only] later
- [ ] t6 `[src:cap]` - quoted mention
- [ ] t7 [src:cap] [mode:crew-ship] - first wins
- [ ] t8 [src:cap bogus:v] - unknown key breaks the group
- [x] t9 [flow:staged mode:crew-ship rev:yes qa:yes] - heavy row (repo: beta) (merged 2026-08-09)
- [ ] t10 [] - empty group
- [ ] t11 [PROSE 2026-08-08, verbatim "a -> b - c"] [src:cap rev:no] - text after a dash-carrying prose group
prose that is not a task line [src:cap]
LINES
  awk_out="$(awk "$AC_DONELINE_AWK"'
    { ac_doneline($0, o); print o["contract"]; delete o }
  ' "$diff_lines")"
  ts_out="$(bun -e '
    const { parseBacklogLine } = await import(process.argv[1]);
    const fs = await import("fs");
    const lines = fs.readFileSync(process.argv[2], "utf8").split("\n");
    if (lines[lines.length - 1] === "") lines.pop();
    for (const l of lines) console.log(parseBacklogLine(l).contract);
  ' "$ROOT/dashboard/lib.ts" "$diff_lines")"
  assert_eq "$ts_out" "$awk_out" "the TS twin and AC_DONELINE_AWK extract the contract byte-identically"
else
  printf 'SKIP: bun not available - the awk/TS contract differential skipped\n'
fi

pass
