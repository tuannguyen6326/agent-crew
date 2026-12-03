#!/usr/bin/env bash
# agents-md-size.test.sh - the repo-root AGENTS.md (the chief's always-loaded
# instruction file; the tracked root CLAUDE.md symlinks to it) is fenced at a
# word ceiling (measured by `wc -w`), with an advance WARNING once it nears
# that ceiling so a reader sees the headroom before the fence fails outright.
# Fails only strictly above the ceiling - the ceiling itself still passes,
# warning included. Negative and warning cases run against synthetic
# fixtures first, then the real file.

. "$(dirname "$0")/helpers.sh" \
  || { printf 'run this suite from tests/sh/ (helpers.sh not found)\n' >&2; exit 1; }

AGENTS_MD_CEILING=3000
AGENTS_MD_WARN=2700

# agents_md_word_check <file> - exit 0 while <file>'s `wc -w` count is at or
# under AGENTS_MD_CEILING, 1 (reason on stderr) once it is over. Prints a
# WARNING line to stderr - exit still 0 - from AGENTS_MD_WARN words up to and
# including the ceiling, naming the file, its word count and the ceiling so a
# reader can see the remaining headroom.
agents_md_word_check() {
  local f="$1" words
  words="$(wc -w <"$f")"
  if [ "$words" -gt "$AGENTS_MD_CEILING" ]; then
    printf 'FAIL(%s): %s words > %s-word ceiling\n' "$(basename "$f")" "$words" "$AGENTS_MD_CEILING" >&2
    return 1
  fi
  if [ "$words" -ge "$AGENTS_MD_WARN" ]; then
    printf 'WARNING(%s): %s words, approaching the %s-word ceiling\n' "$(basename "$f")" "$words" "$AGENTS_MD_CEILING" >&2
  fi
  return 0
}

# mk_words <n> -> path to a fixture holding exactly <n> whitespace-separated
# words - the same %.0s counted-repeat idiom tests/sh/ac-skills-catalog.test.sh
# uses for its oversized name/description fixtures, here with a trailing space
# after each token so `wc -w` sees <n> distinct words rather than one run-on.
mk_words() {
  local n="$1"
  local f="$TMP/words-$n.md"
  printf 'w %.0s' $(seq 1 "$n") >"$f"
  printf '%s\n' "$f"
}

# --- Negative: over the ceiling fails -----------------------------------------

over="$(mk_words $((AGENTS_MD_CEILING + 1)))"
over_out="$(agents_md_word_check "$over" 2>&1 || true)"
assert_fails agents_md_word_check "$over"
assert_contains "$over_out" "$((AGENTS_MD_CEILING + 1))" "the FAIL line names the word count"
assert_contains "$over_out" "$AGENTS_MD_CEILING" "the FAIL line names the ceiling"

# --- Positive: at the ceiling passes, still warning ---------------------------

at_ceiling="$(mk_words "$AGENTS_MD_CEILING")"
out="$(agents_md_word_check "$at_ceiling" 2>&1)" || fail "the ceiling itself must pass"
assert_contains "$out" "WARNING" "the ceiling still warns (the warning band includes it)"

# --- Positive: at the warning floor warns, still passes -----------------------

at_warn="$(mk_words "$AGENTS_MD_WARN")"
out="$(agents_md_word_check "$at_warn" 2>&1)" || fail "the warning floor must still pass"
assert_contains "$out" "WARNING" "the warning floor prints a WARNING line"
assert_contains "$out" "$(basename "$at_warn")" "the WARNING line names the file"
assert_contains "$out" "$AGENTS_MD_WARN" "the WARNING line names the word count"
assert_contains "$out" "$AGENTS_MD_CEILING" "the WARNING line names the ceiling"

# --- Positive: below the warning floor is silent ------------------------------

below_warn="$(mk_words $((AGENTS_MD_WARN - 1)))"
out="$(agents_md_word_check "$below_warn" 2>&1)" || fail "below the warning floor must pass"
assert_eq "$out" "" "below the warning floor is silent"

# --- The real file: passes today ---------------------------------------------
# Called directly (no capture): its stderr - a WARNING once AGENTS.md reaches
# the 2700-word floor, nothing below it - must reach the runner's own output,
# never be swallowed; only a nonzero exit (over the 3000-word ceiling) fails.

agents_md_word_check "$ROOT/AGENTS.md" || fail "the real AGENTS.md must pass today"

pass
