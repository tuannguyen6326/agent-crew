#!/usr/bin/env bash
# ac-harness-hooks.test.sh - the NON-claude primary-harness guard wiring:
# .codex/hooks.json, .opencode/plugins/, .pi/extensions/. The guard STACK is
# claude-first (.claude/settings.json); these surfaces carry the same fleet
# guards to a chief running codex/opencode/pi, so the machine layer no longer
# exists on one harness only. This test is the drift fence: every wired
# script must exist and be executable, the codex guard set must not fall
# behind the claude set, and the plugin/extension sources must stay
# syntactically loadable.

# Fail-closed sourcing: unsourced (suite run outside tests/sh/), errexit is never
# armed and $AC_HOME is the operator's REAL fleet home - abort instead.
. "$(dirname "$0")/helpers.sh" \
  || { printf 'run this suite from tests/sh/ (helpers.sh not found)\n' >&2; exit 1; }

root="$(cd "$(dirname "$0")/../.." && pwd -P)"

# --- .codex/hooks.json -------------------------------------------------------
cx="$root/.codex/hooks.json"
[ -f "$cx" ] || fail "missing $cx - a codex chief has no guard wiring"
jq -e . "$cx" >/dev/null 2>&1 || fail ".codex/hooks.json is not valid JSON"

cx_cmds="$(jq -r '[.hooks[][] | .hooks[]?.command] | .[]' "$cx")"
for g in ac-watch-policy-hook.sh ac-delegation-guard.sh ac-ledger-guard.sh \
         ac-primary-guard.sh; do
  case "$cx_cmds" in *"$g"*) ;; *) fail "codex PreToolUse wiring misses $g" ;; esac
done
case "$(jq -r '[.hooks.Stop[]?.hooks[]?.command] | .[]' "$cx")" in
  *ac-turnend-guard.sh*) ;;
  *) fail "codex Stop wiring misses ac-turnend-guard.sh" ;;
esac
# Every hook carries a timeout so a wedged guard can never pin the harness.
n_hooks="$(jq '[.hooks[][] | .hooks[]?] | length' "$cx")"
n_timeouts="$(jq '[.hooks[][] | .hooks[]? | select(.timeout != null)] | length' "$cx")"
assert_eq "$n_timeouts" "$n_hooks" "every codex hook carries a timeout"

# DRIFT FENCE: every guard script wired for claude PreToolUse must be wired
# for codex too (the payload family is shared). Claude-ONLY surfaces are
# exempt by mechanism, not by list: SessionStart (nudge) and asyncRewake
# (watch-autoarm) do not exist on codex.
cl="$root/.claude/settings.json"
while IFS= read -r script; do
  case "$cx_cmds" in *"$script"*) ;; *) fail "claude wires $script but codex does not - the guard sets drifted" ;; esac
done < <(jq -r '.hooks.PreToolUse[]?.hooks[]?.command, .hooks.UserPromptSubmit[]?.hooks[]?.command' "$cl" | grep -o 'ac-[a-z-]*\.sh')
# The prompt-time recall rides the same claude-shaped payload on codex.
case "$(jq -r '[.hooks.UserPromptSubmit[]?.hooks[]?.command] | .[]' "$cx")" in
  *ac-prompt-recall.sh*) ;;
  *) fail "codex UserPromptSubmit wiring misses ac-prompt-recall.sh" ;;
esac

# --- .claude/settings.json: a blocking guard's verdict must reach claude ------
# Measured on claude 2.1.270 (headless probe, one variable per leg, plus the real
# guard end to end): the harness reads the hook COMMAND's exit status - the docs
# say the command string is passed to `sh -c` and "the exit code from your hook
# command tells Claude Code whether the action should proceed"
# (code.claude.com/docs/en/hooks). A trailing `|| :` therefore turned every
# guard's `exit 2` into 0 and no verdict ever blocked anything, with
# "asyncRewake": true as well as without.
#
# So this asserts the INVARIANT, not its spelling: RUN each wiring line the way
# the harness does and watch the status come back. Two legs per hook, the shape
# .codex/hooks.json already ships - fail open when the script is absent, pass the
# status through when it is not.
#
# The class was "a script that can exit 2" (the blocking hooks), widened here to
# every wired command: ac-sessionstart-nudge.sh and ac-prompt-recall.sh both
# document ALWAYS exiting 0 and neither calls exit 2 (measured: 0 hits each on
# this tree), so they cannot OBJECT the way the six blocking hooks do - but `|| :`
# never cared what a script returned, blocking or not, and a crash nobody wrote
# would have died in the shell exactly like a guard's verdict did. So a script
# that can exit 2 is stubbed to exit 2 (the objects case, unchanged); one that
# cannot is stubbed to an arbitrary non-2 non-zero status (9) to prove PASSTHROUGH
# without pretending it means "block" - that claim is about the harness, an actor
# outside this repo, and this row makes none.
hookdir="$TMP/hookproj"; mkdir -p "$hookdir/bin"
while IFS= read -r cmd; do
  script="$(printf '%s' "$cmd" | grep -o 'ac-[a-z-]*\.sh' | head -1)"
  [ -n "$script" ] || continue
  # Existence is checked BEFORE the class split, because the split reads the
  # script: a wiring line naming a script that is not there would otherwise skip
  # itself silently, and `[ -x "$h" ] || exit 0` would then fail that hook open
  # forever behind a green suite. The refs sweep below cannot cover this - it is
  # built from the codex/opencode/pi surfaces, and ac-watch-autoarm.sh is
  # claude-only.
  [ -x "$root/bin/$script" ] \
    || fail "claude wires bin/$script but it is missing or not executable - that hook is permanently inert"
  # A ported hook's entry is a shim: its verdicts live in the module it
  # starts, and a module that is not there makes the shim a no-op (a deny
  # guard's refusal of every call it sees).
  mod="$(sed -nE 's#^ac_bun_exec_(hook|guard) (src/[a-z0-9-]*\.ts) "\$@"$#\2#p' "$root/bin/$script" | head -n 1)"
  ! grep -q '^ac_bun_exec_' "$root/bin/$script" || [ -n "$mod" ] \
    || fail "bin/$script starts a module this check cannot read - it would skip the module check"
  [ -z "$mod" ] || [ -f "$root/$mod" ] \
    || fail "bin/$script starts $mod, which is missing - that hook is permanently inert"

  if grep -q 'exit 2' "$root/bin/$script" || { [ -n "$mod" ] && grep -q 'exit(2)' "$root/$mod"; }; then
    want=2; desc="objects"
  else
    want=9; desc="exits $want"
  fi
  printf '#!/usr/bin/env bash\nexit %s\n' "$want" >"$hookdir/bin/$script"
  chmod +x "$hookdir/bin/$script"
  rc=0; CLAUDE_PROJECT_DIR="$hookdir" sh -c "$cmd" </dev/null >/dev/null 2>&1 || rc=$?
  assert_eq "$rc" "$want" "$script $desc but its wiring line reports $rc - the status dies in the shell"

  rm -f "$hookdir/bin/$script"
  rc=0; CLAUDE_PROJECT_DIR="$hookdir" sh -c "$cmd" </dev/null >/dev/null 2>&1 || rc=$?
  assert_eq "$rc" "0" "$script is missing and its wiring line reports $rc - a missing hook must never wedge a turn"
done < <(jq -r '.hooks[][] | .hooks[]?.command' "$cl")

# A turn that ends on an API error runs no Stop phase (measured, claude
# 2.1.331: StopFailure fires instead), so the watcher auto-arm rides both
# events with one wiring - a difference between the two is a drift.
autoarm_wiring() { jq -cS --arg ev "$1" '[.hooks[$ev][]?.hooks[]? | select(.command | contains("ac-watch-autoarm.sh"))]' "$cl"; }
assert_eq "$(autoarm_wiring Stop | jq -r 'length')" "1" "claude wires the watcher auto-arm under Stop once"
assert_eq "$(autoarm_wiring StopFailure)" "$(autoarm_wiring Stop)" "and identically under StopFailure - an error-ended turn is a turn end too"

# --- the deny guards without bun: denied or reported, never silently allowed --
# The four PreToolUse guards start through ac_bun_exec_guard, and a guard shim
# that cannot source bin/ac-bun.sh denies too.
for g in ac-primary-guard.sh ac-ledger-guard.sh ac-delegation-guard.sh ac-watch-policy-hook.sh; do
  grep -q '^ac_bun_exec_guard src/' "$root/bin/$g" || fail "bin/$g does not start its module through ac_bun_exec_guard"
  lone="$TMP/lone-$g"; mkdir -p "$lone"
  cp "$root/bin/$g" "$lone/"
  rc=0; err="$(printf '{"tool_name":"Task"}' | "$lone/$g" 2>&1 >/dev/null)" || rc=$?
  assert_eq "$rc" "2" "$g with no bin/ac-bun.sh beside it denies"
  assert_contains "$err" "$g: REFUSED - bin/ac-bun.sh cannot be sourced" "$g says why it denies"
done
# The real primary guard through each wiring line, with no bun on the PATH the
# harness hands it: claude runs the line under `sh -c`, codex under `bash -lc`.
# DISPUTED: whether bun is on the hook's PATH.
# HELD-CONSTANT: the real bin/ac-primary-guard.sh, its wiring line, the payload
# (an Edit on a file in this checkout), AC_CREW_ID, and a HOME with no profile.
nobun="$TMP/nobun"; mkdir -p "$nobun" "$TMP/emptyhome"
for t in bash cat dirname; do ln -s "$(command -v "$t")" "$nobun/$t"; done
pg_pl="{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$root/AGENTS.md\"}}"
cl_pg="$(jq -r '.hooks.PreToolUse[]?.hooks[]?.command' "$cl" | grep 'ac-primary-guard\.sh')"
rc=0; err="$(cd "$root" && printf '%s' "$pg_pl" | env -i PATH="$nobun" HOME="$TMP/emptyhome" AC_CREW_ID=hh1 \
  CLAUDE_PROJECT_DIR="$root" /bin/sh -c "$cl_pg" 2>&1 >/dev/null)" || rc=$?
assert_eq "$rc" "2" "claude: with no bun on PATH the primary guard's wiring denies the edit"
assert_contains "$err" "bun is not on PATH" "claude: the denial names bun"
cx_pg="$(jq -r '.hooks.PreToolUse[]?.hooks[]?.command' "$cx" | grep 'ac-primary-guard\.sh')"
if env -i PATH="$nobun" HOME="$TMP/emptyhome" bash -lc 'command -v bun' >/dev/null 2>&1; then
  printf 'NOTE: codex leg skipped - this host'"'"'s login profile puts bun back on a bun-less PATH\n'
else
  rc=0; err="$(cd "$root" && printf '%s' "$pg_pl" | env -i PATH="$nobun" HOME="$TMP/emptyhome" AC_CREW_ID=hh1 \
    /bin/sh -c "$cx_pg" 2>&1 >/dev/null)" || rc=$?
  assert_eq "$rc" "2" "codex: with no bun on the login PATH the primary guard's wiring denies the edit"
  assert_contains "$err" "bun is not on PATH" "codex: the denial names bun"
fi

# Every script referenced by ANY of the three surfaces exists and executes.
refs="$(cat "$cx" "$root"/.opencode/plugins/*.js "$root"/.pi/extensions/*.ts 2>/dev/null \
  | grep -o 'ac-[a-z-]*\.sh' | sort -u)"
[ -n "$refs" ] || fail "no script references found across the harness surfaces"
while IFS= read -r s; do
  [ -x "$root/bin/$s" ] || fail "wired script bin/$s is missing or not executable"
done <<<"$refs"

# --- .opencode/plugins -------------------------------------------------------
# ONE plugin file carries both duties (one root resolution, one runner).
f="$root/.opencode/plugins/ac-primary-guards.js"
[ -f "$f" ] || fail "missing $f"
grep -q "ac-turnend-guard.sh" "$f" \
  || fail "opencode plugin does not run the turn-end guard"
grep -q "ac-watch-policy-hook.sh" "$f" \
  || fail "opencode plugin does not run the watch policy"
grep -q "ac-prompt-recall.sh" "$f" \
  || fail "opencode plugin does not run the prompt-time recall"

# --- .cursor/hooks.json ------------------------------------------------------
cu="$root/.cursor/hooks.json"
[ -f "$cu" ] || fail "missing $cu - a cursor chief has no guard wiring"
jq -e . "$cu" >/dev/null 2>&1 || fail ".cursor/hooks.json is not valid JSON"
# The shell seatbelt rides beforeShellExecution through the cursor ADAPTER:
# cursor's native payload carries .command (no claude tool_name/tool_input),
# so piping it raw into the watch policy is an inert guard - the adapter
# synthesizes the claude hook shape, exactly as the opencode and pi surfaces
# do in-process.
case "$(jq -r '[.hooks.beforeShellExecution[]?.command] | .[]' "$cu")" in
  *ac-watch-policy-cursor.sh*) ;;
  *) fail "cursor beforeShellExecution wiring misses the watch-policy adapter" ;;
esac
cadapter="$root/bin/ac-watch-policy-cursor.sh"
[ -x "$cadapter" ] || fail "missing or non-executable $cadapter"
rc=0; err="$(printf '{"command":"pkill -f ac-watch"}' | "$cadapter" 2>&1 1>/dev/null)" || rc=$?
assert_eq "$rc" "2" "a watcher-killing shell command is denied through the adapter"
assert_contains "$err" "watch" "the deny carries the policys own reason"
rc=0; printf '{"command":"ls -la"}' | "$cadapter" >/dev/null 2>&1 || rc=$?
assert_eq "$rc" "0" "a benign command passes the adapter"
rc=0; printf 'not json' | "$cadapter" >/dev/null 2>&1 || rc=$?
assert_eq "$rc" "0" "an unparseable payload fails open"
case "$(jq -r '[.hooks.stop[]?.command] | .[]' "$cu")" in
  *ac-turnend-guard-cursor.sh*) ;;
  *) fail "cursor stop wiring misses the turn-end adapter" ;;
esac
case "$(jq -r '[.hooks.sessionStart[]?.command] | .[]' "$cu")" in
  *ac-sessionstart-nudge.sh*) ;;
  *) fail "cursor sessionStart wiring misses the nudge" ;;
esac
# Prompt-time recall rides beforeSubmitPrompt through its own adapter: plain
# stdout is not context on cursor, only a {"continue","additional_context"}
# object is (bin/ac-prompt-recall-cursor.sh; contract in ac-prompt-recall.test.sh).
case "$(jq -r '[.hooks.beforeSubmitPrompt[]?.command] | .[]' "$cu")" in
  *ac-prompt-recall-cursor.sh*) ;;
  *) fail "cursor beforeSubmitPrompt wiring misses the recall adapter" ;;
esac
# Cursor's stop hook cannot block and only a follow-up bounds the nag loop:
# the registration MUST carry Cursor's own loop_limit ceiling (the bound that
# survives a broken adapter).
jq -e '.hooks.stop[0].loop_limit != null' "$cu" >/dev/null \
  || fail "cursor stop registration carries no loop_limit"

# The stop ADAPTER: exit 2 is a silent no-op on cursor's stop, so the guard
# verdict must come back as one {"followup_message": ...} object - and the
# adapter's own ceiling must bite below the registered loop_limit.
adapter="$root/bin/ac-turnend-guard-cursor.sh"
[ -x "$adapter" ] || fail "missing or non-executable $adapter"
stub="$TMP/stub-guard.sh"
printf '#!/usr/bin/env bash\nprintf "beacon stale\\n" >&2\nexit 2\n' >"$stub"
chmod +x "$stub"
out="$(printf '{"loop_count":0}' | AC_TURNEND_GUARD_BIN="$stub" "$adapter")" \
  || fail "the adapter must exit 0 even when the guard objects"
jq -e '.followup_message' <<<"$out" >/dev/null 2>&1 \
  || fail "an objecting guard must surface as followup_message JSON: $out"
case "$(jq -r '.followup_message' <<<"$out")" in
  *"beacon stale"*) ;;
  *) fail "the follow-up must carry the guard's own reason" ;;
esac
out="$(printf '{"loop_count":99}' | AC_TURNEND_GUARD_BIN="$stub" "$adapter")"
[ -z "$out" ] || fail "past the in-script ceiling the adapter must go silent, not nag: $out"
printf '#!/usr/bin/env bash\nexit 0\n' >"$stub"
out="$(printf '{"loop_count":0}' | AC_TURNEND_GUARD_BIN="$stub" "$adapter")"
[ -z "$out" ] || fail "a clean guard verdict must emit nothing: $out"

# --- .pi/extensions ----------------------------------------------------------
f="$root/.pi/extensions/ac-primary-turnend-guard.ts"
[ -f "$f" ] || fail "missing $f"
grep -q "ac-turnend-guard.sh" "$f" || fail "pi extension does not run the turn-end guard"
grep -q "ac-watch-policy-hook.sh" "$f" || fail "pi extension does not run the watch policy"
grep -q "ac-prompt-recall.sh" "$f" || fail "pi extension does not run the prompt-time recall"

# Syntax: every plugin/extension must transpile (bun does not typecheck, so a
# missing pi types package cannot fail this - only real syntax errors do).
if command -v bun >/dev/null 2>&1; then
  for f in "$root"/.opencode/plugins/*.js "$root"/.pi/extensions/*.ts; do
    bun build --no-bundle "$f" >/dev/null 2>&1 \
      || fail "harness plugin/extension does not parse: $f"
  done
fi

pass
