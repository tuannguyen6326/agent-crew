---
name: harness-operations
description: Verified operational facts for the harnesses ac-spawn.sh supports (claude, codex, opencode, pi, cursor, agy, custom). Load before a harness-specific spawn, trust dialog, interrupt, exit, resume or recovery.
---

# harness-operations

The crewchief's verified operational facts for driving a crewmate's harness pane.
This skill owns ONLY the judgment and the short verified facts a crewchief needs; the mechanics live in their scripts and stay authoritative there.

## Scope

Covers only the harnesses Agent Crew currently supports through `bin/ac-spawn.sh`:

- `claude`;
- `codex`;
- `opencode`;
- `pi` (registered, launch/effort/instruction facts verified from its own CLI; behavioural contract unproven - the references file owns the boundary);
- `cursor` (registered; the agent CLI is `cursor-agent`, never bare `cursor`; instruction file LIVE-PROBED: AGENTS.md + root CLAUDE.md, never .claude/CLAUDE.md - the references file owns the boundary);
- `agy` (registered; the agent CLI is `agy` - Antigravity CLI; instruction file LIVE-PROBED: AGENTS.md alone; the crewmate pane arm is LIVE-PROBED too - a bare launch keeps its own default "Auto" agent mode, which writes files and runs shell commands with no `--dangerously-skip-permissions` - the references file owns the boundary);
- a captain-provided custom launch command (`config/launch-<harness>`), which stays unverified unless separately validated.

`orca` is the fleet's one session backend. The per-harness facts below describe each harness's own behavior; a pane mechanic not marked as verified on orca is unverified there (`references/harness-facts.md` owns each fact's own provenance).

Measured, because each changes how a steer lands: a pane's agent starts WITH the pane (its launch command IS the pane's command), so nothing is typed into a booting surface; typed text is chunked, because one large write lost its head; the came-up probe reads the terminal TITLE, so a harness that sets no title stays UNOBSERVABLE and delivery proceeds fail-open; and a closed terminal still serves its retained scrollback, so a successful read is never proof of life. `bin/ac-backend-orca.sh` owns those mechanics - reach for them when a steer or probe behaves unexpectedly, and treat it as the driver's, not the harness's.

## When to load

Load before a harness-specific spawn, trust-dialog response, skill invocation, interrupt, exit, resume, recovery, or adapter verification.

## Source-of-truth split - do not restate the mechanics

- `src/spawn.ts` (started by `bin/ac-spawn.sh`) owns launch-command construction, model and effort flags, session metadata, kickoff delivery, and the supported harness names.
- `bin/ac-backend.sh` owns the composer, submit-verification, focus, blocked-pane detection, and backend lifecycle, implemented by the orca driver (`bin/ac-backend-orca.sh`).
- This skill owns only the verified crewchief-facing facts: busy vs idle evidence; trust and permission dialogs; safe interrupt behavior; exit behavior; resume support and limits; skill-invocation form; known popup or submit hazards; and the evidence required before claiming an operation landed.

## Two rules that apply to every harness

1. Read the target harness from the task meta (`harness=` in `state/<id>.meta`); never guess from your own harness - the crewchief and the crewmate may run different ones.
2. Unknown or custom harness behavior fails closed to natural-language steering or explicit validation, never borrowed keystrokes from another harness.

## Backend-general facts (every harness)

- Send a literal line with `bin/ac-send.sh <id> '<text>'`: it hands the text and its Enter to Orca as one prompt, submit VERIFIED (Orca's delivery receipt, or for a harness Orca cannot observe, a composer-pending check with at most two retry Enters). A send whose submit is never acknowledged exits non-zero with the strand on stderr - that is NOT a landed operation.
- After a strand, resubmit with `bin/ac-send.sh <id> --key Enter`; never re-type the line (a re-type appends to the composer and garbles it). Confirm the resubmit landed by peeking - the key path is not probed (below), so its output is not evidence.
- A pane whose agent status is `blocked` sits on a real interactive dialog only a human can answer. `bin/ac-send.sh` REFUSES ordinary text into it (its trailing Enter would accept the highlighted option, up to a permanent grant). Peek first, then answer with `--key`, or pass `--force` deliberately.
- Read busy vs idle with `bin/ac-crew-state.sh <id>` (deterministic one-line state; `gone` once the window dies, `unobservable: ...` when the backend itself could not be read - never a death) and `bin/ac-peek.sh <id>` (bounded pane tail, each line prefixed `peek| ` so a crewmate's own captain marker cannot false-wake whichever pane is peeking).
- Interrupt with a named key through `bin/ac-send.sh <id> --key Escape` (soft) or `--key C-c` (hard); keys are the deliberate way to answer or interrupt, and never need `--force`. Every key is pressed on a FOCUSED tab but its delivery is UNVERIFIED - a bare key may legitimately redraw nothing, so no verdict is faked and `--key` reports `delivered (unverified)`. Treat the key as landed only once `bin/ac-peek.sh <id>` shows the effect.

## Per-harness facts - read the reference

The harness-specific facts (launch shape, resume support, effort, skill-invocation form, and their code provenance) live in `references/harness-facts.md`.
Read it before acting on a specific harness; it is kept out of the main file so it does not bloat every activation.

## Adding or trusting a new harness

- Every harness fact must be backed by current Agent Crew code, an existing regression test, or an empirical scratch validation recorded in task evidence. Facts for unsupported runtimes must not be imported.
- Adding a harness requires an isolated verification task that checks launch, busy detection, trust dialog, literal send, submit confirmation, interrupt, exit, resume, and skill invocation before the adapter is declared supported.
- Any new mechanic belongs in the owning source (`src/spawn.ts` or `bin/ac-backend.sh`) and its tests before the concise fact is added here.
