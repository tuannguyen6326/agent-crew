# Spec: <change title>

status: draft
change: <change id>
intent: <the intent, relative to this file>
based_on: <earlier change id, or none - full spec when none, delta otherwise>
skills_applied: <policy skills applied while drafting, or none>

## Requirements

- R1. <one observable behavior, traceable to an intent line> Check AC1: <testable check that proves it>
- R2. <...> Check AC2: <...>
- R3. (removed) <why; the number is never reused>

## Design

<Components touched or introduced, their interfaces, data flow, failure behavior, how it fits the existing architecture. A delta spec states what changes against based_on and what stays. Each contract this change alters, by file under contracts/ in this snapshot, or "no contract change".>

## How each constraint in the intent is met

| Constraint | Met by |
| --- | --- |
| <constraint from the intent> | <requirement or design reference> |

## Open questions from the intent

<Each intent question answered with its source, or carried forward as an area of concern.>

## Areas of concern

1. <policy conflict, risk or missing evidence> - owner: <role that resolves it>.

## Out of scope

<What this change deliberately does not do.>
