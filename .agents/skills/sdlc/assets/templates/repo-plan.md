# Plan (<repository>): <change title>

status: draft
change: <change id>
main_plan: <main repository>:<the main plan's repository-relative path>

## Files that change

- <repository-relative path> (new | changed): <what changes> - R1

## Order of work

1. T1 (R1): <smallest safe step, failing check first: RED test name, then GREEN, then VERIFY>
2. T2 (R2): <...; any dependency on another repository's landing>

## Risks

- <risk local to this repository, or a spec area of concern it carries> - <mitigation>

## Proof

- AC1 (R1): <the test or command that proves it>

## Departures from plan

<Empty at first commit. Every later departure is a dated line - what changed and why - added in the same commit as the code that departs, which also updates the sections above to match.>
