#!/usr/bin/env bash
# ac-sdlc-skill.test.sh - the artifact templates the sdlc crew skill ships: one
# per artifact of the chain, each named by SKILL.md, carrying the fields the
# chain's readers key on - and the layout reference that defaults every key a
# fleet's sdlc.md may override.

set -euo pipefail
# Fail-closed sourcing: unsourced (suite run outside tests/sh/), errexit is never
# armed and $AC_HOME is the operator's REAL fleet home - abort instead.
. "$(dirname "$0")/helpers.sh" \
  || { printf 'run this suite from tests/sh/ (helpers.sh not found)\n' >&2; exit 1; }

dir="$ROOT/.agents/skills/sdlc"
skill="$(<"$dir/SKILL.md")"

for t in intent spec plan repo-plan test-plan qa-report release-notes; do
  [ -f "$dir/assets/templates/$t.md" ] || fail "template missing: assets/templates/$t.md"
  assert_contains "$skill" "templates/$t.md" "SKILL.md names the $t template"
done
for field in main_repo: repos: based_on: requested_by:; do
  assert_contains "$(<"$dir/assets/templates/intent.md")" "$field" "intent template carries $field"
done
assert_contains "$(<"$dir/assets/templates/qa-report.md")" "source_sha" "qa report template binds the verdict to the source"
assert_contains "$(<"$dir/assets/templates/release-notes.md")" "source_sha" "release notes bind the change to the source the passing round exercised"

# A departure rewrites the plan to match what is built AND logs itself, so the
# plan reads as the truth of the branch while the departure stays reviewable.
assert_contains "$skill" "updates the plan sections it departs from and adds a dated line under \`## Departures from plan\`" "SKILL.md lets a departure update the plan and log it"
assert_contains "$(<"$dir/assets/templates/repo-plan.md")" "updates the sections above to match" "repo-plan template lets a departure update the plan"
assert_contains "$(<"$ROOT/docs/sdlc-flow.md")" "updates the plan sections it departs from and adds a dated line under \`## Departures from plan\`" "sdlc-flow.md lets a departure update the plan and log it"

# The spec and the repository plan follow the AI-native SDLC playbook's shapes,
# in its order; the staged flow's extra sections ride after them.
headings() { grep '^## ' "$1" | tr '\n' '|'; }
assert_eq "$(headings "$dir/assets/templates/spec.md")" "## Requirements|## Design|## How each constraint in the intent is met|## Open questions from the intent|## Areas of concern|## Out of scope|" "spec template follows the playbook's section order"
assert_contains "$(<"$dir/assets/templates/spec.md")" "skills_applied:" "spec template records the skills applied while drafting"
assert_contains "$(<"$dir/assets/templates/spec.md")" "Check AC1:" "spec template puts each requirement's acceptance check on its line"
assert_eq "$(headings "$dir/assets/templates/repo-plan.md")" "## Files that change|## Order of work|## Risks|## Proof|## Departures from plan|" "repo-plan template follows the playbook's section order"

# A wrong spec is revised through the gate, never edited in place, and keeps
# its requirement numbers so every plan and check that cites them stays valid.
assert_contains "$skill" "spec.md re-accepted at the spec gate" "SKILL.md commits a re-accepted spec as its own commit"
assert_contains "$skill" "(removed)" "SKILL.md keeps a dropped requirement's number"
assert_contains "$(<"$ROOT/docs/sdlc-flow.md")" "re-accepted at the spec gate" "sdlc-flow.md lets a re-accepted spec be committed again"

# The flow follows the AI-native SDLC playbook except where it says so: a
# difference nobody wrote down reads as an oversight to the next editor.
flow="$(<"$ROOT/docs/sdlc-flow.md")"
assert_contains "$flow" "## Deviations from the AI-native SDLC playbook" "sdlc-flow.md lists its deviations from the playbook"
assert_contains "$flow" "every difference is listed here with its reason" "sdlc-flow.md binds a new deviation to a written reason"

# Every layout key a fleet's sdlc.md may override has a default in the layout
# reference SKILL.md routes every path through.
assert_contains "$skill" "references/layout.md" "SKILL.md routes every path through the layout reference"
layout="$(<"$dir/references/layout.md")"
for key in change record slug live snapshot repo_plan intent spec contracts plan test_plan qa_report release_notes requirements tech contracts_live regression incidents; do
  assert_contains "$layout" "| \`$key\` |" "the layout reference defines the $key key"
done

pass
