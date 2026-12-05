#!/usr/bin/env bash
# ac-skills-catalog.test.sh - the catalog-wide schema contract for the built-in
# skill packages under .agents/skills/. Asserts every TRACKED SKILL.md complies
# with the Agent Skills specification (https://agentskills.io/specification):
# dir == name, portable lowercase name <=64, non-empty description <=1024
# (and the catalog's descriptions together within the skill listing budget),
# top-level frontmatter keys limited to the supported set (no non-standard
# `user-invocable`), metadata values all strings, no reference `.md` content
# misplaced under assets/, and SKILL.md stays < 500 lines. Scope is
# git-tracked packages ONLY - transient learned skills seeded into a worktree
# (they carry legacy `origin: learned` and are governed by ac-learn.sh's
# emitter + read-compat, not this contract) are excluded by construction.
# Negative cases prove each rule bites.

# Fail-closed sourcing: unsourced (suite run outside tests/sh/), errexit is never
# armed and $AC_HOME is the operator's REAL fleet home - abort instead.
. "$(dirname "$0")/helpers.sh" \
  || { printf 'run this suite from tests/sh/ (helpers.sh not found)\n' >&2; exit 1; }

# check_skill <SKILL.md path> - exit 0 if the package complies, 1 (with a reason
# on stderr) otherwise. Derives the package dir/name from the path.
check_skill() {
  local f="$1" dir pkg
  dir="$(dirname "$f")"
  pkg="$(basename "$dir")"
  awk -v pkg="$pkg" '
    function bad(msg) { if (rc==0) { rc=1; reason=msg } }
    /^---[[:space:]]*$/ { d++; if (d==2) endfence=1; next }
    d!=1 { next }
    {
      line=$0
      if (line ~ /^[[:space:]]/) {                       # indented (metadata entry)
        if (inmeta && line ~ /^[[:space:]]+[^:[:space:]][^:]*:/) {
          val=line; sub(/^[[:space:]]+[^:]+:[[:space:]]*/, "", val); sub(/[[:space:]]+$/, "", val)
          if (val ~ /^-?[0-9][0-9_]*$/ || val ~ /^-?[0-9]*\.[0-9]+$/)
            bad("metadata value must be a string (numeric): " line)
          else {
            lv=tolower(val)
            if (lv=="true"||lv=="false"||lv=="yes"||lv=="no"||lv=="on"||lv=="off"||lv=="null"||val=="~")
              bad("metadata value must be a string (bool/null): " line)
          }
        }
        next
      }
      inmeta=0
      if (line ~ /^#/) next                              # comment line
      if (line !~ /^[A-Za-z0-9_-]+:/) { bad("malformed frontmatter line: " line); next }
      key=line; sub(/:.*/, "", key)
      val=line; sub(/^[^:]*:[[:space:]]*/, "", val); sub(/[[:space:]]+$/, "", val)
      # Supported top-level keys per the Agent Skills spec (the set the official
      # skills-ref validator enforces): name, description, license, allowed-tools,
      # compatibility, metadata. `user-invocable` is called out for a clear reason.
      if (key=="user-invocable")
        bad("non-standard top-level key: user-invocable")
      else if (key!="name" && key!="description" && key!="license" && key!="allowed-tools" && key!="compatibility" && key!="metadata")
        bad("unsupported top-level key: " key)
      if (key=="name") {
        haveName=1
        if (val!=pkg) bad("name (" val ") != package dir (" pkg ")")
        if (length(val)>64) bad("name > 64 chars")
        if (val !~ /^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/ || val ~ /--/) bad("name not a portable slug: " val)
      }
      if (key=="description") {
        haveDesc=1
        if (length(val)<1) bad("description empty")
        if (length(val)>1024) bad("description > 1024 chars")
      }
      if (key=="metadata") inmeta=1
    }
    END {
      if (rc==0 && !endfence) bad("no closing frontmatter fence")
      if (rc==0 && !haveName)  bad("missing required name")
      if (rc==0 && !haveDesc)  bad("missing required description")
      if (rc!=0) { print "INVALID(" pkg "): " reason > "/dev/stderr"; exit 1 }
    }
  ' "$f" || return 1
  # Progressive disclosure: reference docs (.md) belong under references/, never
  # under assets/ (assets/ holds runtime artifacts like compose.yaml).
  if [ -d "$dir/assets" ] && grep -q . < <(find "$dir/assets" -maxdepth 1 -type f -name '*.md'); then
    printf 'INVALID(%s): reference .md under assets/ (belongs in references/)\n' "$pkg" >&2
    return 1
  fi
  # Size ceiling: each SKILL.md stays < 500 lines (AGENTS.md section 12).
  local lines
  lines="$(wc -l <"$f")"
  if [ "$lines" -ge 500 ]; then
    printf 'INVALID(%s): SKILL.md >= 500 lines (%s)\n' "$pkg" "$lines" >&2
    return 1
  fi
  return 0
}

# skill_verb_refs <SKILL.md> - one `ac-<x>.sh<TAB><verb>` line per script
# mention inside an inline backtick span or a fenced block. <verb> is the first
# whitespace-separated token after the script when it is a plain verb (a flag,
# a `<placeholder>` or a quoted argument leaves it empty). Inline spans are
# joined with a newline so a script in one span never borrows a verb from the
# next; a `$(bin/ac-x.sh verb)` sheds its closing paren.
skill_verb_refs() {
  awk '
    /^```/ { fence = !fence; next }
    {
      text = ""
      if (fence) text = $0
      else {
        s = $0
        while (match(s, /`[^`]+`/)) {
          text = text "\n" substr(s, RSTART + 1, RLENGTH - 2)
          s = substr(s, RSTART + RLENGTH)
        }
      }
      while (match(text, /bin\/ac-[a-z0-9-]+\.sh/)) {
        script = substr(text, RSTART + 4, RLENGTH - 4)
        text = substr(text, RSTART + RLENGTH)
        verb = ""
        if (match(text, /^[ \t]+[^ \t\n]+/)) {
          tok = substr(text, RSTART, RLENGTH)
          sub(/^[ \t]+/, "", tok); sub(/[),.;:]+$/, "", tok)
          if (tok ~ /^[a-z][a-z0-9-]*$/) verb = tok
        }
        print script "\t" verb
      }
    }' "$1"
}

# script_verbs <ac-x.sh> - path to the cached list of verbs bin/<script>
# dispatches: plain-token case arms (`verb)`, `verb|alias)`, and a spaced
# `"" | verb | alias)` whose empty alternative names no verb) and `cmd_<verb>()`
# functions, the shapes the bin/ scripts use. A ported entry is a shim over
# src/<x>.ts (`ac_bun_exec src/<x>.ts`), whose dispatch is read instead: the
# `case "verb":` arms, the `cmd === "verb"` / `verb === "verb"` / `args[0]
# === "verb"` (or `!==`) tests, the `"verb"` members of an
# `[...].includes(cmd | verb | args[0])` list, and the keys of an object
# literal the module indexes as `<table>[cmd | verb]` or `hasOwn(<table>,
# cmd | verb)`. Empty for a single-purpose script, which then has
# nothing to check a verb against.
script_verbs() {
  local cache="$TMP/verbs/$1" module
  if [ ! -f "$cache" ]; then
    mkdir -p "$TMP/verbs"
    module="$(sed -n 's/^ac_bun_exec \(src\/[a-z0-9-]*\.ts\).*/\1/p' "$ROOT/bin/$1" | head -n 1)"
    if [ -n "$module" ] && [ -f "$ROOT/$module" ]; then
      awk '
        NR == FNR {
          s = $0; while (match(s, /[A-Za-z_][A-Za-z0-9_]*\[(cmd|verb)\]/)) { t = substr(s, RSTART, RLENGTH); sub(/\[.*/, "", t); table[t] = 1; s = substr(s, RSTART + RLENGTH) }
          s = $0; while (match(s, /hasOwn\([A-Za-z_][A-Za-z0-9_]*, (cmd|verb)\)/)) { t = substr(s, RSTART + 7, RLENGTH - 7); sub(/,.*/, "", t); table[t] = 1; s = substr(s, RSTART + RLENGTH) }
          next
        }
        /^[ \t]*case "[a-z][a-z0-9-]*":/ { s = $0; sub(/^[ \t]*case "/, "", s); sub(/".*/, "", s); print s }
        /(cmd|verb|args\[0\]) [!=]== "[a-z][a-z0-9-]*"/ { s = $0; while (match(s, /(cmd|verb|args\[0\]) [!=]== "[a-z][a-z0-9-]*"/)) { t = substr(s, RSTART, RLENGTH); sub(/^[^"]*"/, "", t); sub(/"$/, "", t); print t; s = substr(s, RSTART + RLENGTH) } }
        /\]\.includes\((cmd|verb|args\[0\])/ { s = $0; sub(/\]\.includes\(.*/, "", s); while (match(s, /"[a-z][a-z0-9-]*"/)) { print substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH) } }
        /^const [A-Za-z_][A-Za-z0-9_]*.*= \{/ { t = $0; sub(/^const /, "", t); sub(/[^A-Za-z0-9_].*/, "", t); if (t in table) { lit = 1; sub(/^[^{]*\{/, "") } }
        lit {
          s = $0; if (sub(/\}.*/, "", s)) lit = 0
          n = split(s, a, ","); for (i = 1; i <= n; i++) { k = a[i]; sub(/:.*/, "", k); gsub(/[ \t"]/, "", k); if (k ~ /^[a-z][a-z0-9_-]*$/) print k }
        }
      ' "$ROOT/$module" "$ROOT/$module" | sort -u >"$cache"
      printf '%s\n' "$cache"
      return 0
    fi
    awk '
      /^[ \t]*(""|[a-z][a-z0-9-]*)([ \t]*\|[ \t]*(""|[a-z][a-z0-9-]*))*\)/ {
        s = $0; sub(/^[ \t]+/, "", s); sub(/\).*/, "", s); gsub(/[ \t]/, "", s)
        n = split(s, a, "|"); for (i = 1; i <= n; i++) if (a[i] != "\"\"") print a[i]
      }
      /^cmd_[a-z0-9_]+\(\)/ {
        s = $0; sub(/^cmd_/, "", s); sub(/\(\).*/, "", s); gsub(/_/, "-", s); print s
      }' "$ROOT/bin/$1" | sort -u >"$cache"
  fi
  printf '%s\n' "$cache"
}

# check_skill_verbs <SKILL.md path> - print one `skill <pkg>: bin/ac-x.sh <verb>
# - <why>` line per dead mention; exit 1 if any.
check_skill_verbs() {
  local f="$1" pkg script verb cache rc=0
  pkg="$(basename "$(dirname "$f")")"
  while IFS=$'\t' read -r script verb; do
    if [ ! -f "$ROOT/bin/$script" ]; then
      printf 'skill %s: bin/%s%s - script missing\n' "$pkg" "$script" "${verb:+ $verb}"
      rc=1; continue
    fi
    [ -n "$verb" ] || continue
    cache="$(script_verbs "$script")"
    [ -s "$cache" ] || continue
    if ! grep -qxF -- "$verb" "$cache"; then
      printf 'skill %s: bin/%s %s - verb not dispatched\n' "$pkg" "$script" "$verb"
      rc=1
    fi
  done < <(skill_verb_refs "$f" | sort -u)
  return "$rc"
}

# --- Positive: every tracked built-in package complies -----------------------

skills=()
while IFS= read -r rel; do
  [ -n "$rel" ] && skills+=("$rel")
done < <(git -C "$ROOT" ls-files -- '.agents/skills/' | grep -E '/SKILL\.md$')
[ "${#skills[@]}" -ge 11 ] || fail "expected >=11 tracked built-in skill packages, found ${#skills[@]}"
found_debrief=0
for rel in "${skills[@]}"; do
  case "$rel" in */debrief/SKILL.md) found_debrief=1 ;; esac
  check_skill "$ROOT/$rel" || fail "built-in package fails the schema contract: $rel"
done
[ "$found_debrief" = 1 ] || fail "catalog scan did not reach the real .agents/skills (debrief missing)"

# --- Supervision prose: a usage percentage never gates work, beside limited: -
# A chief sees a percentage on many surfaces (a status line, a usage banner, a
# spawn warning) but only the limited: wake itself is a stop; the Supervision
# section states that distinction next to the limited: wake entry.
tl_skill="$ROOT/.agents/skills/task-lifecycle/SKILL.md"
assert_contains "$(cat "$tl_skill")" "limited:" \
  "task-lifecycle Supervision still names the limited: wake"
assert_contains "$(cat "$tl_skill")" "never a reason to hold, serialize, throttle or ask the captain" \
  "task-lifecycle Supervision states a usage percentage never gates work"

# --- Listing budget: the catalog's descriptions fit Claude Code's listing -----
# Claude Code lists every skill name but keeps descriptions only within a
# character budget of 1% of the context window, dropping the least-invoked
# skills' descriptions first - the rarely-loaded chief skills whose
# descriptions AGENTS.md section 12 uses as its trigger index. The fleet's
# share is 6000 characters, leaving the rest of the budget to the harness's
# own skills, the fleet-learned skills seeded beside these and the captain's
# plugins (https://code.claude.com/docs/en/skills#skill-descriptions-are-cut-short).

desc_budget=6000

# desc_total <SKILL.md...> - the summed length of the packages' descriptions.
desc_total() {
  awk '
    FNR == 1 { d = 0 }
    /^---[[:space:]]*$/ { d++; next }
    d == 1 && /^description:/ { s = $0; sub(/^description:[[:space:]]*/, "", s); sub(/[[:space:]]+$/, "", s); total += length(s) }
    END { print total + 0 }
  ' "$@"
}

# check_desc_budget <SKILL.md...> - exit 0 when the descriptions fit, 1 with
# the total and the three largest on stderr otherwise.
check_desc_budget() {
  local total
  total="$(desc_total "$@")"
  [ "$total" -le "$desc_budget" ] && return 0
  {
    printf 'skill descriptions total %s chars, over the %s listing budget; largest:\n' "$total" "$desc_budget"
    for f in "$@"; do printf '%s %s\n' "$(desc_total "$f")" "$(basename "$(dirname "$f")")"; done | sort -rn | head -n 3
  } >&2
  return 1
}

skill_paths=()
for rel in "${skills[@]}"; do skill_paths+=("$ROOT/$rel"); done
check_desc_budget "${skill_paths[@]}" || fail "the built-in catalog's descriptions overflow the skill listing budget"

# --- Positive synthetic: minimal and string-metadata packages accepted --------

mk_pkg() { # mk_pkg <name> <frontmatter-body...>  -> prints the SKILL.md path
  local name="$1"; shift
  local d="$TMP/cat/$name"
  mkdir -p "$d"
  { printf -- '---\n'; printf '%s\n' "$@"; printf -- '---\n\n# %s\n' "$name"; } >"$d/SKILL.md"
  printf '%s\n' "$d/SKILL.md"
}

good_min="$(mk_pkg good-min 'name: good-min' 'description: A minimal valid package.')"
check_skill "$good_min" || fail "minimal name+description package must be accepted"

# The shape ac-learn.sh emits after this migration: string metadata (quoted epoch).
good_meta="$(mk_pkg good-meta 'name: good-meta' 'description: A learned package.' 'metadata:' '  origin: learned' '  landed: "1784426868"')"
check_skill "$good_meta" || fail "package with all-string metadata must be accepted"

# --- Negative: each rule bites ------------------------------------------------

n_userinv="$(mk_pkg n-userinv 'name: n-userinv' 'description: has a banned key.' 'user-invocable: true')"
assert_fails check_skill "$n_userinv"        # unsupported top-level key: user-invocable

n_otherkey="$(mk_pkg n-otherkey 'name: n-otherkey' 'description: has an unknown key.' 'internal: true')"
assert_fails check_skill "$n_otherkey"        # unsupported top-level key

n_metaint="$(mk_pkg n-metaint 'name: n-metaint' 'description: integer metadata.' 'metadata:' '  landed: 1784426868')"
assert_fails check_skill "$n_metaint"         # non-string (integer) metadata

n_metabool="$(mk_pkg n-metabool 'name: n-metabool' 'description: boolean metadata.' 'metadata:' '  internal: true')"
assert_fails check_skill "$n_metabool"        # non-string (boolean) metadata

n_mismatch="$(mk_pkg n-mismatch 'name: not-the-dir' 'description: name != dir.')"
assert_fails check_skill "$n_mismatch"        # name/dir mismatch

bigname="$(printf 'a%.0s' $(seq 1 70))"
n_bigname="$(mk_pkg "$bigname" "name: $bigname" 'description: oversized name.')"
assert_fails check_skill "$n_bigname"         # name > 64 chars

bigdesc="$(printf 'x%.0s' $(seq 1 1100))"
n_bigdesc="$(mk_pkg n-bigdesc 'name: n-bigdesc' "description: $bigdesc")"
assert_fails check_skill "$n_bigdesc"         # description > 1024 chars

n_emptydesc="$(mk_pkg n-emptydesc 'name: n-emptydesc' 'description:')"
assert_fails check_skill "$n_emptydesc"       # empty description

# The listing budget binds the SUM: seven packages each under the per-package
# cap together overflow it, while one of them alone fits.
budget_pkgs=()
for i in 1 2 3 4 5 6 7; do
  budget_pkgs+=("$(mk_pkg "n-budget-$i" "name: n-budget-$i" "description: $(printf 'y%.0s' $(seq 1 1000))")")
done
check_desc_budget "${budget_pkgs[0]}" || fail "one description under the budget must pass"
assert_fails check_desc_budget "${budget_pkgs[@]}"   # 7000 chars > the listing budget

# Misplaced reference content: a .md under assets/ instead of references/.
n_misplaced="$(mk_pkg n-misplaced 'name: n-misplaced' 'description: misplaced reference.')"
mkdir -p "$TMP/cat/n-misplaced/assets"
printf '# a reference doc\n' >"$TMP/cat/n-misplaced/assets/guide.md"
assert_fails check_skill "$n_misplaced"       # reference .md under assets/

# SKILL.md >= 500 lines: AGENTS.md's ceiling, otherwise unenforced.
n_toolong_dir="$TMP/cat/n-toolong"
mkdir -p "$n_toolong_dir"
{
  printf -- '---\nname: n-toolong\ndescription: oversized skill file.\n---\n\n'
  for i in $(seq 1 500); do printf 'line %s\n' "$i"; done
} >"$n_toolong_dir/SKILL.md"
assert_fails check_skill "$n_toolong_dir/SKILL.md"    # SKILL.md >= 500 lines

# --- Verb lint: every quoted `bin/ac-<x>.sh <verb>` is a live script + verb ---
# A skill teaches concrete commands; a renamed verb would otherwise leave it
# teaching a dead one with nothing catalog-wide noticing.

misses="$TMP/verb-misses"
: >"$misses"
for rel in "${skills[@]}"; do
  check_skill_verbs "$ROOT/$rel" >>"$misses" || true
done
if [ -s "$misses" ]; then
  cat "$misses" >&2
  fail "skill text quotes a script or verb that no longer exists ($(wc -l <"$misses" | tr -d ' ') miss(es) above)"
fi

# Positive synthetic: dispatched verbs, flags, placeholders, a `$(...)` verb, a
# fenced-block mention, a single-purpose script's positional, and two adjacent
# spans that must NOT be read as script+verb.
p_verbs="$(mk_pkg p-verbs 'name: p-verbs' 'description: quotes live commands.')"
{
  printf 'Run `bin/ac-room.sh gate-route <family> <stage>` then `bin/ac-spawn.sh --roomchief <family>`.\n'
  printf 'Peek with `bin/ac-peek.sh <id>`; the base is `$(bin/ac-ship.sh base)`; also `bin/ac-merge-local.sh myid`.\n'
  printf 'Adjacent spans: `bin/ac-ship.sh` `nosuchverb`.\n'
  printf '```bash\n<distro>/bin/ac-verify.sh codereview --repo "$PWD"\n```\n'
  printf 'Ported dispatch shapes: `bin/ac-wake-drain.sh ack <id>`, `bin/ac-backlog.sh fields -`, `bin/ac-dashboard.sh restart`, `bin/ac-task.sh update-note <id>`, `bin/ac-brain.sh links-to`.\n'
} >>"$p_verbs"
check_skill_verbs "$p_verbs" || fail "live script+verb mentions must pass the verb lint"

# Negative synthetic: a missing script and a verb the script does not dispatch,
# each reported as one `skill <pkg>: bin/ac-x.sh <verb> - <why>` line.
n_verbs="$(mk_pkg n-verbs 'name: n-verbs' 'description: quotes dead commands.')"
printf 'Run `bin/ac-nope.sh foo` and `bin/ac-room.sh nosuchverb <family>`.\n' >>"$n_verbs"
printf 'Ported dispatch shapes: `bin/ac-wake-drain.sh akc <id>`, `bin/ac-task.sh strat <id>`, `bin/ac-brain.sh recal`.\n' >>"$n_verbs"
n_out="$(check_skill_verbs "$n_verbs" || true)"
assert_fails check_skill_verbs "$n_verbs"
assert_contains "$n_out" 'skill n-verbs: bin/ac-nope.sh foo - script missing' "missing script is one miss line"
assert_contains "$n_out" 'skill n-verbs: bin/ac-room.sh nosuchverb - verb not dispatched' "undispatched verb is one miss line"
assert_contains "$n_out" 'skill n-verbs: bin/ac-wake-drain.sh akc - verb not dispatched' "an args[0] test is read as dispatch"
assert_contains "$n_out" 'skill n-verbs: bin/ac-task.sh strat - verb not dispatched' "a verb table's shorthand keys are read as dispatch"
assert_contains "$n_out" 'skill n-verbs: bin/ac-brain.sh recal - verb not dispatched' "a multi-line verb table's keys are read as dispatch"

pass
