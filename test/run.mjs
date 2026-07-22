// Golden-file test suite.
//
// Runs every module under examples/ through parse -> elaborate -> compile ->
// simulate, always executing the first active event in the event queue, and
// compares the final state against test/expected.txt.

import { readFileSync, writeFileSync } from "node:fs";
import { readdir } from "node:fs/promises";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

import { parse } from "../src/parser.mjs";
import * as Elaborator from "../src/Elaborator.mjs";
import * as Compiler from "../src/Compiler.mjs";
import * as V from "../src/Verilog.mjs";
import * as BeltMapString from "@rescript/runtime/lib/es6/Belt_MapString.js";

const root = fileURLToPath(new URL("..", import.meta.url));
const examplesDir = join(root, "examples");
const goldenPath = join(root, "test", "expected.txt");

// Some examples model free-running clocks and never terminate, so stepping is
// capped. The cap is part of the golden output: changing it changes results.
const MAX_STEPS = 4000;

async function findExamples(dir) {
  const out = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const p = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...(await findExamples(p)));
    else if (entry.name.endsWith(".sv")) out.push(p);
  }
  // Sort so the golden file has a stable order independent of the filesystem.
  return out.sort();
}

// ReScript exceptions carry RE_EXN_ID rather than a JS message.
function describeError(e) {
  if (e && e.RE_EXN_ID) {
    const id = String(e.RE_EXN_ID);
    return e._1 === undefined ? id : `${id}: ${e._1}`;
  }
  return e instanceof Error ? `${e.name}: ${e.message}` : String(e);
}

// Advance one step, mirroring what a user clicking through the UI would do:
// prefer the first active event, then drain inactive, then NBA, then time.
function step(s) {
  const q0 = s.queue.length > 0 ? s.queue[0][1] : null;
  if (q0) {
    for (let i = 0; i < q0.active.length; i++) {
      if (V.event_active(s, s.time, i)) return V.run_event("SingleStep", s, i);
    }
  }
  if (V.inactive_done_active(s, s.time)) return V.run_inactive_done(s);
  if (V.nba_done_active(s, s.time)) return V.run_nba_done(s);
  if (V.time_active(s)) return V.run_time(s);
  return null; // quiescent
}

function runExample(source) {
  const p = parse(source);
  if (p.TAG !== "ParseOk") return { outcome: "parse-failed" };

  let s;
  try {
    s = V.run_init(V.build_state(Compiler.compile(Elaborator.elaborate(p._0))));
  } catch (e) {
    return { outcome: "rejected", error: describeError(e) };
  }

  let steps = 0;
  try {
    for (; steps < MAX_STEPS; steps++) {
      const next = step(s);
      if (next === null) break;
      s = next;
    }
  } catch (e) {
    return { outcome: "threw", steps, error: describeError(e) };
  }

  return {
    outcome: steps >= MAX_STEPS ? "step-limit" : "quiescent",
    steps,
    status: s.status,
    time: s.time,
    output: s.output,
    env: BeltMapString.toArray(s.env),
    conts: s.cont_env,
    procs: s.proc_env
  };
}

function format(name, r) {
  const lines = [`===== ${name} =====`, `outcome: ${r.outcome}`];
  if (r.error !== undefined) lines.push(`error:   ${r.error}`);
  if (r.steps !== undefined) lines.push(`steps:   ${r.steps}`);
  if (r.outcome === "quiescent" || r.outcome === "step-limit") {
    lines.push(`status:  ${JSON.stringify(r.status)}`);
    lines.push(`time:    ${r.time}`);
    lines.push(`output:  ${JSON.stringify(r.output)}`);
    lines.push(`env:     ${JSON.stringify(r.env)}`);
    lines.push(`conts:   ${JSON.stringify(r.conts)}`);
    lines.push(`procs:   ${JSON.stringify(r.procs)}`);
  }
  return lines.join("\n");
}

const files = await findExamples(examplesDir);
if (files.length === 0) {
  console.error("No .sv files found under examples/");
  process.exit(1);
}

const actual =
  files
    .map(f => format(relative(root, f), runExample(readFileSync(f, "utf8"))))
    .join("\n\n") + "\n";

if (process.argv.includes("--update")) {
  writeFileSync(goldenPath, actual);
  console.log(`Wrote ${relative(root, goldenPath)} (${files.length} examples)`);
  process.exit(0);
}

let expected;
try {
  expected = readFileSync(goldenPath, "utf8");
} catch {
  console.error(
    `Missing ${relative(root, goldenPath)}. Create it with: npm run test:update`
  );
  process.exit(1);
}

if (actual === expected) {
  console.log(`ok - ${files.length} examples match ${relative(root, goldenPath)}`);
  process.exit(0);
}

// Report only the examples whose blocks differ, rather than a whole-file diff.
const blocks = t => new Map(
  t.trimEnd().split("\n\n").map(b => [b.split("\n")[0], b])
);
const a = blocks(actual), e = blocks(expected);
const names = [...new Set([...a.keys(), ...e.keys()])].sort();
const changed = names.filter(n => a.get(n) !== e.get(n));

console.error(`FAIL - ${changed.length} of ${files.length} examples differ\n`);
for (const n of changed) {
  console.error(n.replace(/=/g, "").trim());
  console.error("  expected:\n" + (e.get(n) ?? "    (absent)").split("\n").slice(1).map(l => "    " + l).join("\n"));
  console.error("  actual:\n" + (a.get(n) ?? "    (absent)").split("\n").slice(1).map(l => "    " + l).join("\n"));
  console.error("");
}
console.error(`Run 'npm run test:update' to accept these changes.`);
process.exit(1);
