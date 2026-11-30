// watch.test.ts - what src/watch.ts brought into src/lib.ts, held to the bash
// it twins: DECISION_RE against the value bin/ac-lib.sh sets, watcherBeatPath
// against ac_watcher_beat_path, pidChain against ac_pid_chain over one live
// process tree, brainMarkerAge / brainFreshen against ac_brain_marker_age /
// ac_brain_freshen - which bin/ac-prompt-recall.sh keeps calling - under one
// PATH `date` and a `bun` stub that logs the sync each side fires, and
// claudeTranscriptPath against ac_claude_transcript_path. The CLI
// contract is tests/sh/ac-watch.test.sh's. pausedWaitExpired and rowForId are new
// (watch-stale-wakes-unbounded, STALE DEFERRAL) - no bash original exists to
// twin, so they are plain unit tests of the pure predicates declaredWait
// calls; the stateful cap/resurface/hold integration is tests/sh/ac-watch.test.sh's.
// cappedTickDelta is new too (remote-poll-ceiling-counts-sleep) - same shape,
// a pure unit test of the one arithmetic checkRemote's ceiling loop charges
// per tick; no bash original to twin since the ceiling was never bash's.
import { afterAll, expect, test } from "bun:test";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, statSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { autoarmIncumbentOrphaned, cappedTickDelta, pausedWaitExpired, rowForId } from "../../src/lib.ts";
import { acDoneline } from "../../src/backlog.ts";

const ROOT = join(import.meta.dir, "..", "..");
const BIN = join(ROOT, "bin");
const LIB = join(ROOT, "src", "lib.ts");
const LIBSEND = join(ROOT, "src", "lib-send.ts");
const W = realpathSync(mkdtempSync(join(tmpdir(), "ac-watch-ts-")));
afterAll(() => rmSync(W, { recursive: true, force: true }));

type Run = { code: number | null; out: string; err: string };

// Both sides start in ROOT, so a detached sync inherits the same cwd.
function bash(script: string, env: Record<string, string>, args: string[] = []): Run {
  const r = Bun.spawnSync(["/bin/bash", "-c", script, BIN, ...args], {
    cwd: ROOT,
    env: { PATH: process.env.PATH!, LC_ALL: "C", ...env },
    stdout: "pipe",
    stderr: "pipe",
  });
  return { code: r.exitCode, out: r.stdout.toString(), err: r.stderr.toString() };
}

function twin(body: string, env: Record<string, string>): Run {
  const r = Bun.spawnSync(
    [process.execPath, "-e", `const L = { ...await import(${JSON.stringify(LIB)}), ...await import(${JSON.stringify(LIBSEND)}) }; const say = (s) => process.stdout.write(String(s)); ${body}`],
    { cwd: ROOT, env: { PATH: process.env.PATH!, LC_ALL: "C", ...env }, stdout: "pipe", stderr: "pipe" },
  );
  return { code: r.exitCode, out: r.stdout.toString(), err: r.stderr.toString() };
}

let n = 0;
function dir(name: string): string {
  const d = join(W, `${name}${n++}`);
  mkdirSync(d, { recursive: true });
  return d;
}

function exe(path: string, body: string): void {
  writeFileSync(path, body);
  chmodSync(path, 0o755);
}

test("DECISION_RE is the value ac-lib.sh sets: its default, an exported value, an empty one", () => {
  for (const env of [{}, { AC_DECISION_RE: "decide" }, { AC_DECISION_RE: "" }]) {
    const want = bash('. "$0/ac-lib.sh"; printf "%s" "$AC_DECISION_RE"', env).out;
    expect(twin("say(L.DECISION_RE)", env).out).toBe(want);
  }
}, 30000);

test("watcherBeatPath names the beacon ac_watcher_beat_path names, a refused scope the fleet's", () => {
  const sd = dir("beat");
  for (const scope of ["", "f1", "fam_2-x", "a/b", "a.b", "..", " f", "café"]) {
    const want = bash('. "$0/ac-lib.sh"; . "$0/ac-wake-lib.sh"; ac_watcher_beat_path "$1" "$2"', {}, [sd, scope]).out;
    expect([scope, twin(`say(L.watcherBeatPath(${JSON.stringify(sd)}, ${JSON.stringify(scope)}) + "\\n")`, {}).out]).toEqual([scope, want]);
  }
}, 60000);

// One tree both sides read at once: a sleep under a bash under this runner, so
// the chain is the same live ancestry up to init.
test("pidChain names the chain ac_pid_chain names: a live tree, a dead pid, no integer, init", async () => {
  const holder = Bun.spawn(["/bin/bash", "-c", "sleep 30 & wait"], { stdout: "ignore", stderr: "ignore" });
  try {
    let leaf = "";
    for (let i = 0; i < 100 && leaf === ""; i++) {
      for (const l of Bun.spawnSync(["ps", "-o", "pid=,ppid=,comm=", "-A"]).stdout.toString().split("\n")) {
        const f = l.trim().split(/\s+/);
        if (f[1] === String(holder.pid) && /(^|\/)sleep$/.test(f[2] ?? "")) leaf = f[0]!;
      }
      if (leaf === "") Bun.sleepSync(50);
    }
    expect(leaf).not.toBe("");
    const dead = Bun.spawnSync(["/bin/sh", "-c", "echo $$"]).stdout.toString().trim();
    for (const pid of [leaf, String(holder.pid), dead, "1", "0", "abc"]) {
      const want = bash('. "$0/ac-lib.sh"; ac_pid_chain "$1"', {}, [pid]).out;
      expect([pid, twin(`say(L.pidChain(${JSON.stringify(pid)}) + "\\n")`, {}).out]).toEqual([pid, want]);
    }
    // No pid, or an empty one (`${1:-$$}`), chains from the caller itself: the
    // sides are two processes under this runner, alike from the runner up.
    const own = (chain: string): string[] => [chain.split(" < ")[0]!.replace(/^[0-9]+/, "P"), chain.split(" < ").slice(1).join(" < ")];
    const self = own(bash('. "$0/ac-lib.sh"; ac_pid_chain ""', {}).out);
    expect(self[0]).toBe("P(bash)");
    for (const arg of ["", '""']) expect(own(twin(`say(L.pidChain(${arg}) + "\\n")`, {}).out)).toEqual(["P(bun)", self[1]!]);
  } finally {
    holder.kill();
    await holder.exited;
  }
}, 60000);

// A clock both sides read through PATH's date, and a bun that only logs: the
// shim ac-brain.sh execs it, so a fired sync is one line in the log.
function freshenWorld(): { home: string; env: Record<string, string>; log: string } {
  const d = dir("brain");
  const stub = join(d, "stub");
  mkdirSync(stub);
  const log = join(d, "fired.log");
  exe(join(stub, "date"), `#!/bin/sh\ncase "$1" in +%s) printf '%s\\n' "$STUB_NOW" ;; *) exec /bin/date "$@" ;; esac\n`);
  exe(join(stub, "bun"), `#!/bin/sh\nprintf '%s\\n' "$*" >>${JSON.stringify(log)}\n`);
  const home = join(d, "home");
  mkdirSync(join(home, "state"), { recursive: true });
  mkdirSync(join(home, "config"), { recursive: true });
  return { home: realpathSync(home), env: { PATH: `${stub}:${process.env.PATH}`, AC_HOME: home, STUB_NOW: "2000000000" }, log };
}

// The sync is detached: a side that says it fired is waited for, one that
// did not gets a moment to prove it fired nothing.
const settle = (log: string, fired: boolean): string => {
  for (let i = 0; i < 100 && fired && !existsSync(log); i++) Bun.sleepSync(50);
  Bun.sleepSync(fired ? 100 : 300);
  return existsSync(log) ? readFileSync(log, "utf8") : "";
};

test("brainMarkerAge reads ac_brain_marker_age's age: no marker -1, a marker by date(1)'s clock, homeless the refusal", () => {
  const w = freshenWorld();
  const marker = join(w.home, "state", ".brain-last-sync");
  const age = (): [string, string] => [bash('. "$0/ac-lib.sh"; ac_brain_marker_age', w.env).out, twin("say(L.brainMarkerAge() + '\\n')", w.env).out];
  let [want, got] = age();
  expect(want).toBe("-1\n");
  expect(got).toBe(want);
  writeFileSync(marker, "");
  utimesSync(marker, 1999999000, 1999999000);
  [want, got] = age();
  expect(want).toBe("1000\n");
  expect(got).toBe(want);
  const { AC_HOME: _, ...homeless } = w.env;
  const b = bash('. "$0/ac-lib.sh"; ac_brain_marker_age; echo "rc=$?"', homeless);
  const t = twin("const a = L.brainMarkerAge(); say(a === null ? 'rc=1\\n' : a + '\\n')", homeless);
  expect(t.out).toBe(b.out);
  expect(t.err).toBe(b.err);
}, 60000);

test("brainFreshen fires when ac_brain_freshen fires, the same sync, and touches the same attempt stamp", () => {
  type Shape = { name: string; db: boolean; valve?: string; marker?: number | null; attempt?: number | null; iv?: string };
  const shapes: Shape[] = [
    { name: "no brain", db: false, marker: null },
    { name: "valve off", db: true, valve: "off", marker: null },
    { name: "never synced", db: true, marker: null },
    { name: "fresh marker", db: true, marker: 1999999900 },
    { name: "stale marker", db: true, marker: 1999990000 },
    { name: "stale marker, fresh attempt", db: true, marker: 1999990000, attempt: 1999999900 },
    { name: "stale marker, stale attempt", db: true, marker: 1999990000, attempt: 1999990000 },
    { name: "interval no integer", db: true, marker: null, iv: "abc" },
    { name: "interval 0", db: true, marker: 1999999999, iv: "0" },
  ];
  for (const s of shapes) {
    const runs: { fired: string; log: string; attempt: string }[] = [];
    for (const side of ["bash", "twin"] as const) {
      const w = freshenWorld();
      const st = join(w.home, "state");
      if (s.db) writeFileSync(join(st, "brain.sqlite"), "");
      if (s.valve) writeFileSync(join(w.home, "config", "brain-auto-sync"), `${s.valve}\n`);
      if (s.marker != null) {
        writeFileSync(join(st, ".brain-last-sync"), "");
        utimesSync(join(st, ".brain-last-sync"), s.marker, s.marker);
      }
      if (s.attempt != null) {
        writeFileSync(join(st, ".brain-freshen-attempt"), "");
        utimesSync(join(st, ".brain-freshen-attempt"), s.attempt, s.attempt);
      }
      const env = s.iv === undefined ? w.env : { ...w.env, AC_BRAIN_SYNC_IV: s.iv };
      const r = side === "bash" ? bash('. "$0/ac-lib.sh"; ac_brain_freshen', env) : twin("say(L.brainFreshen() ? 'fired\\n' : '')", env);
      const attempt = join(st, ".brain-freshen-attempt");
      runs.push({
        fired: r.out,
        log: settle(w.log, r.out !== "").replaceAll(w.home, "HOME"),
        attempt: !existsSync(attempt) ? "absent" : s.attempt == null ? "created" : Math.floor(statSync(attempt).mtimeMs / 1000) === s.attempt ? "kept" : "touched",
      });
    }
    expect([s.name, runs[1]]).toEqual([s.name, runs[0]]);
  }
}, 120000);

test("claudeTranscriptPath finds the one transcript ac_claude_transcript_path finds, the root read as its capture read it", () => {
  const sid = "0b1c2d3e-4f50-6172-8394-a5b6c7d8e9f0";
  const rows: { name: string; env: (d: string) => Record<string, string>; seed: string[] }[] = [
    { name: "AC_CLAUDE_TRANSCRIPT_ROOT", env: (d) => ({ AC_CLAUDE_TRANSCRIPT_ROOT: `${d}/tr` }), seed: ["tr/-w-a"] },
    { name: "a root ending in one LF", env: (d) => ({ AC_CLAUDE_TRANSCRIPT_ROOT: `${d}/tr\n` }), seed: ["tr/-w-a"] },
    { name: "a root ending in two LFs", env: (d) => ({ AC_CLAUDE_TRANSCRIPT_ROOT: `${d}/tr\n\n` }), seed: ["tr/-w-a"] },
    { name: "CLAUDE_CONFIG_DIR's projects", env: (d) => ({ CLAUDE_CONFIG_DIR: `${d}/cfg` }), seed: ["cfg/projects/-w-a"] },
    { name: "HOME's .claude/projects", env: () => ({}), seed: ["hh/.claude/projects/-w-a"] },
    { name: "no transcript", env: (d) => ({ AC_CLAUDE_TRANSCRIPT_ROOT: `${d}/tr` }), seed: [] },
    { name: "two transcripts", env: (d) => ({ AC_CLAUDE_TRANSCRIPT_ROOT: `${d}/tr` }), seed: ["tr/-w-a", "tr/-w-b"] },
  ];
  for (const r of rows) {
    const d = dir("tp");
    for (const s of r.seed) {
      mkdirSync(join(d, s), { recursive: true });
      writeFileSync(join(d, s, `${sid}.jsonl`), "{}\n");
    }
    const env = { HOME: join(d, "hh"), ...r.env(d) };
    const want = bash('. "$0/ac-lib.sh"; ac_claude_transcript_path "$1"; printf "rc=%s" "$?"', env, [sid]);
    const got = twin(`const p = L.claudeTranscriptPath(${JSON.stringify(sid)}); say(p === null ? "rc=1" : p + "\\nrc=0")`, env);
    expect([r.name, got.out]).toEqual([r.name, want.out]);
  }
}, 60000);

test("pausedWaitExpired is true once the line's own until epoch is no later than now - the caller, not this predicate, confirms the verb", () => {
  const saved = process.env.EPOCHSECONDS;
  process.env.EPOCHSECONDS = "1700000000";
  try {
    expect(pausedWaitExpired("paused: a ci run - resumes when it finishes")).toBe(false);
    expect(pausedWaitExpired("paused: a ci run until 1699999999 - resumes then")).toBe(true);
    expect(pausedWaitExpired("paused: a ci run until 1700000000 - resumes then")).toBe(true);
    expect(pausedWaitExpired("paused: a ci run until 1700000001 - resumes then")).toBe(false);
    expect(pausedWaitExpired("⏺ paused: a ci run until 1699999999 - resumes then")).toBe(true);
    expect(pausedWaitExpired("paused: a ci run until 2026-11-01 - a date, not an epoch")).toBe(false);
    expect(pausedWaitExpired("paused: back until 10:30 - a clock time, not an epoch")).toBe(false);
    expect(pausedWaitExpired("paused: run until 3 tests pass - a count, not an epoch")).toBe(false);
    expect(pausedWaitExpired("paused: a ci run until abc - no real epoch")).toBe(false);
  } finally {
    if (saved === undefined) delete process.env.EPOCHSECONDS;
    else process.env.EPOCHSECONDS = saved;
  }
});

test("rowForId reads the exact row for an id, else its family's, else null", () => {
  const ledger = {
    rc: 0 as const,
    text: "# Backlog\n\n## In flight\n\n- [ ] t1 - one task\n- [ ] fam [EPIC] - a family row\n\n## Queued\n\n## Done\n",
  };
  expect(rowForId("t1", ledger)).toBe("- [ ] t1 - one task");
  expect(rowForId("fam-design", ledger)).toBe("- [ ] fam [EPIC] - a family row");
  expect(rowForId("ghost", ledger)).toBe(null);
  expect(rowForId("t1", { rc: 1 })).toBe(null);
  expect(rowForId("t1", { rc: 2 })).toBe(null);
});

test("rowForId's hold field (acDoneline) is how declaredWait's backlog-hold reads a captain hold", () => {
  const ledger = { rc: 0 as const, text: "- [ ] held1 [@held] - parked by the captain\n- [ ] free1 - not held\n" };
  expect(acDoneline(rowForId("held1", ledger)!).hold).toBe("1");
  expect(acDoneline(rowForId("free1", ledger)!).hold).toBe("");
});

// autoarmIncumbentOrphaned: a marked incumbent's recorded holder is the
// SESSION-LOCK pid at the hook arm that marked it. "gone" is released
// (either signal alone is enough - a mismatch survives a coincidentally-live
// recorded pid, a dead recorded pid survives a coincidental match); a holder
// still live AND still the current one is not.
test("autoarmIncumbentOrphaned: empty marker never orphaned; a live matching holder never is; a dead or mismatched one always is", () => {
  const live = String(process.pid);
  // Synchronous spawn waited to completion: dead by the time stdout is read.
  const dead = Bun.spawnSync(["/bin/sh", "-c", "echo $$"]).stdout.toString().trim();
  expect(autoarmIncumbentOrphaned("", live)).toBe(false);
  expect(autoarmIncumbentOrphaned(live, live)).toBe(false);
  expect(autoarmIncumbentOrphaned(dead, dead)).toBe(true);
  expect(autoarmIncumbentOrphaned(dead, live)).toBe(true);
  expect(autoarmIncumbentOrphaned(live, dead)).toBe(true);
});

// checkRemote's ceiling loop charges cappedTickDelta(now, last-tick, cap)
// each 0.2 s tick. A host sleep between two ticks shows up as one huge
// delta (seconds() keeps advancing through it); a steady hang shows up as
// a run of small ones.
test("cappedTickDelta: a sleep-sized jump between two ticks charges at most the cap, so it cannot alone blow the ceiling", () => {
  const cap = 2n;
  const ceiling = 120n;
  let last = 1000n;
  let charged = 0n;
  // Ten ordinary 0.2 s ticks, rounded to 1 s resolution: at most 1 per tick.
  for (const now of [1000n, 1000n, 1001n, 1001n, 1001n, 1002n, 1002n, 1002n, 1003n, 1003n]) {
    charged += cappedTickDelta(now, last, cap);
    last = now;
  }
  expect(charged).toBeLessThan(ceiling);
  // The host sleeps for 900 s between this tick and the last one recorded.
  const slept = cappedTickDelta(last + 900n, last, cap);
  expect(slept).toBe(cap);
  charged += slept;
  last += 900n;
  expect(charged).toBeLessThan(ceiling);
  // One more post-wake tick, 1 s later: still nowhere near the ceiling.
  charged += cappedTickDelta(last + 1n, last, cap);
  expect(charged).toBeLessThan(ceiling);
});

test("cappedTickDelta: a steady hang, no jumps, still accumulates past the ceiling exactly as an uncapped wall-clock sum would", () => {
  const cap = 2n;
  const ceiling = 5n;
  let last = 0n;
  let charged = 0n;
  let tripped = false;
  for (let now = 0n; now <= ceiling + 1n; now += 1n) {
    charged += cappedTickDelta(now, last, cap);
    last = now;
    if (charged >= ceiling) {
      tripped = true;
      break;
    }
  }
  expect(tripped).toBe(true);
  expect(charged).toBeGreaterThanOrEqual(ceiling);
});

test("cappedTickDelta: a negative or zero delta (a clock that did not advance, or went backward) never charges", () => {
  expect(cappedTickDelta(1000n, 1000n, 2n)).toBe(0n);
  expect(cappedTickDelta(999n, 1000n, 2n)).toBe(0n);
});
