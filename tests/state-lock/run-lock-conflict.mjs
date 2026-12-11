#!/usr/bin/env node
// Reproduces the "two terminals run plan at the same time" case from the
// acceptance criteria against the backend the environments use: the native
// "oss" backend, served here by a local object store (moto, S3 API) and a local
// Table Store protocol stub (tests/state-lock/ots_stub.py).
//
// Terminal A holds the lock (an apply parked at the confirmation prompt);
// terminal B then runs plan and must fail with "Error acquiring the state lock"
// carrying the OTSConditionCheckFailException of the lock-table conditional write.
//
// Required:
//   BACKEND_CONFIG  path to the -backend-config file handed to every terraform
//                   command here (run-offline.sh generates it at run time into
//                   the gitignored tests/state-lock/.run/ directory).
// Optional:
//   TF              terraform binary (default: terraform)
//   STUB_LOG        request log of the lock-table stub; when set, the script
//                   waits for the PutRow that takes the lock instead of the
//                   confirmation prompt
import { spawn, spawnSync } from "node:child_process";
import { mkdtempSync, copyFileSync, rmSync, existsSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const backendConfig = process.env.BACKEND_CONFIG;
if (!backendConfig || !existsSync(backendConfig)) {
  console.error("BACKEND_CONFIG is required (path to the -backend-config file).");
  process.exit(2);
}
if (!process.env.ALICLOUD_ACCESS_KEY || !process.env.ALICLOUD_SECRET_KEY) {
  console.error("ALICLOUD_ACCESS_KEY / ALICLOUD_SECRET_KEY must be exported.");
  process.exit(2);
}

const tf = process.env.TF || "terraform";
const stubLog = process.env.STUB_LOG;
const here = path.dirname(fileURLToPath(import.meta.url));
const work = mkdtempSync(path.join(tmpdir(), "tf-lock-"));

copyFileSync(path.join(here, "main.tf"), path.join(work, "main.tf"));
console.log(`backend config: ${path.basename(backendConfig)} (temporary file, same one passed to init)`);

function run(args) {
  const r = spawnSync(tf, args, { cwd: work, encoding: "utf8" });
  return { code: r.status, out: `${r.stdout || ""}${r.stderr || ""}` };
}

async function waitFor(pred, ms, label) {
  const start = Date.now();
  while (!pred()) {
    if (Date.now() - start > ms) throw new Error(`timeout waiting for ${label}`);
    await new Promise((r) => setTimeout(r, 250));
  }
}

const lockTaken = () =>
  Boolean(stubLog) && existsSync(stubLog) && readFileSync(stubLog, "utf8").includes("/putrow");

console.log("=== step 1: terraform init, object store + Table Store lock table");
const init = run(["init", "-input=false", "-no-color", `-backend-config=${backendConfig}`]);
console.log(init.out.trim());
if (init.code !== 0) {
  console.error("init failed");
  process.exit(1);
}

console.log("");
console.log("=== step 2: terminal A starts apply and takes the state lock");
const a = spawn(tf, ["apply", "-no-color"], { cwd: work, stdio: ["pipe", "pipe", "pipe"] });
let aOut = "";
a.stdout.on("data", (d) => { aOut += d.toString(); });
a.stderr.on("data", (d) => { aOut += d.toString(); });
await waitFor(() => lockTaken() || aOut.includes("Do you want to perform these actions"), 90000, "the state lock");
console.log("terminal A holds the lock and waits at the confirmation prompt.");

console.log("");
console.log("=== step 3: terminal B runs plan while the lock is held");
const b = run(["plan", "-input=false", "-no-color", "-lock-timeout=0s"]);
console.log(b.out.trim());
const lockError = b.code !== 0 && b.out.includes("Error acquiring the state lock");

console.log("");
console.log("=== step 4: terminal A cancels, the lock is released");
a.stdin.write("no\n");
const aExit = await new Promise((res) => a.on("close", (code) => res(code)));
console.log(`terminal A exited with code ${aExit}`);

console.log("");
console.log("=== step 5: plan succeeds again after the lock is released");
const c = run(["plan", "-input=false", "-no-color", "-lock-timeout=0s"]);
console.log(c.out.trim().split("\n").slice(-3).join("\n"));

const ok = lockError && c.code === 0;
console.log("");
console.log(`RESULT: ${ok ? "PASS" : "FAIL"} lock_conflict=${lockError} release_plan_exit=${c.code}`);
rmSync(work, { recursive: true, force: true });
process.exit(ok ? 0 : 1);
