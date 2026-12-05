#!/usr/bin/env bash
# ac-spawn-recover.test.sh - the widened --recover guard for a crewmate or
# roomchief whose pane/tab was destroyed (contract: GUARDED RECOVERY in
# bin/ac-spawn.sh's header). Three probe states, three verdicts: ALIVE (0)
# refuses as a duplicate, UNOBSERVABLE (2) refuses naming the backend, and
# only a DEFINITE gone (1) recovers - the recorded worktree is reused (no new
# lease, no reset, no branch change), one fresh pane opens the ordinary spawn
# way, the recorded claude session is resumed in it, the meta's window field
# alone is rewritten, and state/<id>.status gains a `recovered:` line.
. "$(dirname "$0")/helpers.sh" \
  || { printf 'run this suite from tests/sh/ (helpers.sh not found)\n' >&2; exit 1; }

make_fake_orca
printf '\342\234\263 fake\n' >"$FAKE_ORCA/.default-title"
# Pinned explicitly so this section does not depend on the no-config default.
printf 'orca\n' >"$AC_HOME/config/backend"
export AC_SPAWN_SETTLE=0
export AC_KICKOFF_READY_BUDGET=5

make_home
repo="$(make_repo proj)"

# A claude stub so the claude-harness spawns pass ac-spawn's command -v check;
# the fake orca never executes the launch line.
mkdir -p "$TMP/stub"
printf '#!/usr/bin/env bash\nsleep 300\n' >"$TMP/stub/claude"
chmod +x "$TMP/stub/claude"
export PATH="$TMP/stub:$PATH"

meta_field() { awk -v k="$2" 'index($0, k "=") == 1 { print substr($0, length(k) + 2) }' "$1"; }
kill_pane() { rm -f "$FAKE_ORCA/terminals/$(fake_pane "$1")".*; }

# --- nothing to recover ------------------------------------------------------------

err="$("$BIN/ac-spawn.sh" nometa "$repo" --recover 2>&1)" && fail "--recover with no meta must refuse"
assert_contains "$err" "nothing to recover" "a missing meta is named as nothing to recover"

# --- a crewmate: alive refuses, unobservable refuses, gone recovers ----------------

"$BIN/ac-brief.sh" r1 proj --mode local-only >/dev/null
"$BIN/ac-spawn.sh" r1 "$repo" --harness claude --mode local-only >/dev/null 2>&1 \
  || fail "the claude crewmate must spawn"
meta="$AC_HOME/state/r1.meta"
old_handle="$(cat "$AC_HOME/state/.pane-r1")"
old_sid="$(meta_field "$meta" session_id)"
old_wt="$(meta_field "$meta" worktree)"
[ -n "$old_sid" ] || fail "fixture: the claude spawn must record a session_id"
[ -d "$old_wt" ] || fail "fixture: the recorded worktree must exist"
cp "$AC_HOME/data/r1/brief.md" "$TMP/brief.before"
cp "$AC_HOME/data/r1/kickoff.md" "$TMP/kickoff.before"
printf 'wip\n' >"$old_wt/wip.txt"

# ALIVE (0): the duplicate-agent refusal stands, nothing is touched.
err="$("$BIN/ac-spawn.sh" r1 "$repo" --recover 2>&1)" && fail "--recover must refuse while the pane is ALIVE"
assert_contains "$err" "LIVE" "the alive refusal says why"
assert_eq "$(cat "$AC_HOME/state/.pane-r1")" "$old_handle" "an alive refusal keeps the pane handle"
assert_eq "$(meta_field "$meta" window)" "orca:$(fake_pane r1)" "an alive refusal keeps the meta window"

# UNOBSERVABLE (2): the backend cannot answer - never a verdict about the pane.
# DISPUTED: whether the backend can be read. HELD-CONSTANT: the pane's own
# files are all still there, so the pane really is alive.
: >"$FAKE_ORCA/.terminal-api-down"
err="$("$BIN/ac-spawn.sh" r1 "$repo" --recover 2>&1)" && rc=0 || rc=$?
rm -f "$FAKE_ORCA/.terminal-api-down"
[ "${rc:-0}" != 0 ] || fail "--recover must refuse when the backend is UNOBSERVABLE"
assert_contains "$err" "BACKEND could not be READ" "the unobservable refusal blames the backend, not the pane"
assert_eq "$(cat "$AC_HOME/state/.pane-r1")" "$old_handle" "an unobservable refusal keeps the pane handle"

# GONE (1): recovered in place.
kill_pane r1
: >"$FAKE_ORCA/log"
out="$("$BIN/ac-spawn.sh" r1 "$repo" --recover 2>/dev/null)" || fail "--recover must accept a DEFINITELY gone pane"
assert_contains "$out" "recovered r1" "the outcome line names the recovery"
new_handle="$(cat "$AC_HOME/state/.pane-r1")"
[ "$new_handle" != "$old_handle" ] || fail "recovery must open a FRESH pane"
assert_eq "$(meta_field "$meta" window)" "orca:$(fake_pane r1)" "the meta window field follows the fresh pane"
assert_eq "$(meta_field "$meta" worktree)" "$old_wt" "the recorded worktree is reused, never re-leased"
assert_eq "$(meta_field "$meta" session_id)" "$old_sid" "the session id is untouched"
assert_eq "$(meta_field "$meta" kind)" "ship" "the rest of the meta is untouched"
assert_eq "$(cat "$old_wt/wip.txt")" "wip" "uncommitted work in the worktree is untouched"
cmp -s "$AC_HOME/data/r1/brief.md" "$TMP/brief.before" || fail "the brief is untouched"
cmp -s "$AC_HOME/data/r1/kickoff.md" "$TMP/kickoff.before" || fail "the original kickoff file is untouched"
assert_contains "$(tail -n 1 "$AC_HOME/state/r1.status")" "recovered:" "the status log gains a recovered: line"
buf="$(cat "$(fake_orca_buf r1)")"
assert_contains "$buf" "claude --permission-mode auto --resume $old_sid" "the fresh pane resumes the recorded session"
assert_contains "$buf" "AC_FLEET_STATE=" "the crewmate's launch env rides the resume line (its completion push needs it)"
assert_contains "$buf" "AC_CREW_ID=r1" "the crewmate's own id rides the resume line"
assert_contains "$buf" "has been RECOVERED" "the agent is told its pane was recovered"
# The pane can die mid-turn, killing whatever command was running - a push, a
# PR create, a test run - so the agent reconciles before it continues.
assert_contains "$buf" "killed mid-way" "...that a command running when the pane died may not have finished"
assert_contains "$buf" "git status" "...and what to check before re-running it"
case "$buf" in *"nothing lost"*) fail "recovery never promises nothing was lost: $buf" ;; esac
case "$(cat "$FAKE_ORCA/log")" in *"terminal close"*) fail "recovery closes nothing - the old pane was already gone" ;; esac
assert_contains "$(cat "$FAKE_ORCA/log")" "terminal create" "the fresh pane lands the ordinary spawn way"

# ...and once recovered it is ALIVE again: a second --recover refuses.
err="$("$BIN/ac-spawn.sh" r1 "$repo" --recover 2>&1)" && fail "a recovered pane is alive - a second --recover must refuse"
assert_contains "$err" "LIVE" "the second refusal says why"

# Two recovers of one id OVERLAPPING (a roomchief and the crewchief acting on
# the same gone pane) would each read it gone and each open a pane - the second
# typing its own `claude --resume` into the first one's live session. The id
# claim, taken before the probe, serializes them: the second reads the first
# one's pane ALIVE and refuses. A barrier in `terminal create` holds the first
# one INSIDE its window create while the second starts; the second is given up
# to 2s to reach a create of its own (an unclaimed recover does) before release.
kill_pane r1
mkdir -p "$TMP/slowtab"
printf '#!/usr/bin/env bash\ncase "$*" in *"terminal create"*) echo x >>%q; while [ ! -e %q ]; do sleep 0.05; done ;; esac\nexec %q "$@"\n' \
  "$TMP/arrived" "$TMP/go" "$(command -v orca)" >"$TMP/slowtab/orca"
chmod +x "$TMP/slowtab/orca"
rm -f "$TMP/arrived" "$TMP/go"
: >"$FAKE_ORCA/log"
( rc=0; PATH="$TMP/slowtab:$PATH" "$BIN/ac-spawn.sh" r1 "$repo" --recover >"$TMP/rA.out" 2>&1 || rc=$?; echo "$rc" >"$TMP/rA.rc" ) &
rApid=$!
i=0; until [ -s "$TMP/arrived" ] || [ "$i" -ge 100 ]; do sleep 0.1; i=$((i + 1)); done
[ -s "$TMP/arrived" ] || fail "fixture: the first recover must reach its window create"
( rc=0; PATH="$TMP/slowtab:$PATH" "$BIN/ac-spawn.sh" r1 "$repo" --recover >"$TMP/rB.out" 2>&1 || rc=$?; echo "$rc" >"$TMP/rB.rc" ) &
rBpid=$!
i=0; until [ "$(wc -l <"$TMP/arrived" | tr -d ' ')" -ge 2 ] || [ "$i" -ge 20 ]; do sleep 0.1; i=$((i + 1)); done
: >"$TMP/go"
wait "$rApid" "$rBpid"
assert_eq "$(grep -c 'terminal create' "$FAKE_ORCA/log")" "1" "overlapping recovers open ONE pane"
assert_eq "$(cat "$TMP/rA.rc") $(cat "$TMP/rB.rc")" "0 1" "the first recovers, the second refuses"
assert_contains "$(cat "$TMP/rB.out")" "LIVE" "...reading the first one's pane alive"

# --- a roomchief: same guard, its own scope on the resume line ---------------------

"$BIN/ac-room.sh" post famr crewchief "the captain order for famr, posted before the promote" >/dev/null
"$BIN/ac-spawn.sh" --roomchief famr --harness claude >/dev/null 2>&1 || fail "the roomchief must promote"
cmeta="$AC_HOME/state/famr-chief.meta"
csid="$(meta_field "$cmeta" session_id)"
[ -n "$csid" ] || fail "fixture: the roomchief must record a session_id"

err="$("$BIN/ac-spawn.sh" --roomchief famr --recover 2>&1)" && fail "a live roomchief must not be recovered over"
assert_contains "$err" "LIVE" "the live roomchief refusal says why"

kill_pane famr-chief
printf '85\n' >"$AC_HOME/config/compact-pct"
"$BIN/ac-spawn.sh" --roomchief famr --recover >/dev/null 2>&1 || fail "a gone roomchief tab must recover"
rm -f "$AC_HOME/config/compact-pct"
assert_eq "$(meta_field "$cmeta" window)" "orca:$(fake_pane famr-chief)" "the roomchief meta window follows the fresh pane"
assert_eq "$(meta_field "$cmeta" kind)" "roomchief" "the roomchief meta is otherwise untouched"
cbuf="$(cat "$(fake_orca_buf famr-chief)")"
assert_contains "$cbuf" "AC_SCOPE=famr" "the roomchief resumes under its own scope"
assert_contains "$cbuf" "CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=85" "the resumed roomchief keeps config/compact-pct"
assert_contains "$cbuf" "claude --permission-mode auto --resume $csid" "the roomchief's session is resumed"
assert_contains "$cbuf" 'AC_WATCH_ONLY=$(bin/ac-ready.sh watch-set famr)' "the roomchief is told to re-arm its family watcher, which died with the tab"
# --recover is claude-only (gated above), so the hook resumes with the
# session and re-arms at the next turn end - the rebind notice must say so,
# with hand-arm as the fallback (same defect as the charter above).
assert_contains "$cbuf" "the auto-arm hook re-arms it at your next turn end; hand-arm it yourself only if it has not by then" \
  "the rebind notice defers to the hook, hand-arm as the fallback"
assert_contains "$(tail -n 1 "$AC_HOME/state/famr-chief.status")" "recovered:" "the roomchief status log gains a recovered: line"

# --- claude-teams: a claude crewmate launched through `orca claude-teams` ------------

"$BIN/ac-brief.sh" t1 proj --mode local-only >/dev/null
printf 'fleet layer\n' >"$AC_HOME/CREWMATE.md"
"$BIN/ac-spawn.sh" t1 "$repo" --harness claude-teams --model opus --mode local-only >/dev/null 2>&1 \
  || fail "a claude-teams crewmate must spawn"
tmeta="$AC_HOME/state/t1.meta"
tsid="$(meta_field "$tmeta" session_id)"
[ -n "$tsid" ] || fail "a claude-teams spawn pins a claude session id"
assert_contains "$(cat "$(fake_orca_buf t1)")" "orca claude-teams --permission-mode auto --session-id $tsid --model opus" \
  "the crewmate launches through orca claude-teams"
assert_eq "$(meta_field "$tmeta" harness)" "claude" "every later step treats it as claude"
assert_eq "$(meta_field "$tmeta" launch)" "claude-teams" "the meta records the teams launch"
[ -f "$(meta_field "$tmeta" worktree)/.claude/CLAUDE.md" ] || fail "the claude instruction file is seeded"

kill_pane t1
"$BIN/ac-spawn.sh" t1 "$repo" --recover >/dev/null 2>&1 || fail "a gone claude-teams pane must recover"
assert_contains "$(cat "$(fake_orca_buf t1)")" "orca claude-teams --permission-mode auto --resume $tsid" \
  "recovery resumes through orca claude-teams"

# --- claude-teams + a CUSTOM template the rewrite cannot apply to: spawn ----------
# refuses before any pane opens or any meta is written.
# teamsLaunch's regex is a prefix match on "claude " - a custom config/launch-
# claude whose rendered line does not start with that (e.g. a template built
# for a different frontend) makes the rewrite a no-op, so the pane would
# silently launch plain claude while the meta still claimed claude-teams.

printf 'sleep 300\n' >"$AC_HOME/config/launch-claude"
"$BIN/ac-brief.sh" tc1 proj --mode local-only >/dev/null
: >"$FAKE_ORCA/log"
err="$("$BIN/ac-spawn.sh" tc1 "$repo" --harness claude-teams --mode local-only 2>&1)" \
  && fail "claude-teams over a custom template the rewrite cannot apply to must refuse"
assert_contains "$err" "claude-teams" "the refusal names the harness"
assert_contains "$err" "launch-claude" "the refusal names the template"
[ ! -f "$AC_HOME/state/tc1.meta" ] || fail "the refused spawn must not write a meta"
case "$(cat "$FAKE_ORCA/log")" in *"terminal create"*) fail "the refused spawn must not open a pane" ;; esac

# --recover is UNAFFECTED by a bad custom template: spawnLaunch's resumeSid
# branch renders the built-in "claude --resume ..." line unconditionally,
# never reaching config/launch-claude, so a bad template left in place (or
# installed after the original spawn, while the pane was down) cannot hit
# the no-op - recovery still rewrites through orca claude-teams.
rm -f "$AC_HOME/config/launch-claude"
"$BIN/ac-brief.sh" tc2 proj --mode local-only >/dev/null
"$BIN/ac-spawn.sh" tc2 "$repo" --harness claude-teams --mode local-only >/dev/null 2>&1 \
  || fail "fixture: a default-template claude-teams crewmate must spawn"
tc2meta="$AC_HOME/state/tc2.meta"
tc2sid="$(meta_field "$tc2meta" session_id)"
[ -n "$tc2sid" ] || fail "fixture: the claude-teams spawn must record a session_id"
kill_pane tc2
printf 'sleep 300\n' >"$AC_HOME/config/launch-claude"
"$BIN/ac-spawn.sh" tc2 "$repo" --recover >/dev/null 2>&1 \
  || fail "--recover must still succeed with a bad template present (resumeSid skips it)"
assert_contains "$(cat "$(fake_orca_buf tc2)")" "orca claude-teams --permission-mode auto --resume $tc2sid" \
  "recovery still rewrites through orca claude-teams, ignoring the unrelated bad template"
rm -f "$AC_HOME/config/launch-claude"

pass
