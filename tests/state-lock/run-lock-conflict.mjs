#!/usr/bin/env node
// Reproduces the "two terminals run plan at the same time" case from the
// acceptance criteria against the same backend the environments use: the native
// "s3" backend, backed here by an S3-compatible object store plus a
// DynamoDB-compatible lock table served by the local mock.
//
// Terminal A holds the lock (an apply waiting for confirmation); terminal B
// then runs plan and must fail with "Error acquiring the state lock".
//
// Required:
//   BACKEND_CONFIG  path to the -backend-config file used by every terraform
//                   command here (run-offline.sh builds it from
//                   tests/state-lock/backend-mock.hcl plus the mock endpoint).
//                   Passing the same file to init and to both terminals is what
//                   makes this the same code path as envs/<env>.
// Optional:
//   TF              terraform binary (default: terraform)
import { spawn, spawnSync } from "node:child_process";
import { mkdtempSync, copyFileSync, rmSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const backendConfig = process.env.BACKEND_CONFIG;
if (!backendConfig || !existsSync(backendConfig)) {
  console.error("BACKEND_CONFIG is required (path to the -backend-config file).");
  process.exit(2);
}
if (!process.env.AWS_ACCESS_KEY_ID || !process.env.AWS_SECRET_ACCESS_KEY) {
  console.error("AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY must be exported.");
  process.exit(2);
}

const tf = process.env.TF || "terraform";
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

console.log("=== step 1: terraform init, object store + lock table");
const init = run(["init", "-input=false", "-no-color", `-backend-config=${backendConfig}`]);
console.log(init.out.trim());
if (init.code !== 0) {
  console.error("init failed");
  process.exit(1);
}

console.log("");
console.log("=== step 2: terminal A starts apply and holds the state lock");
const a = spawn(tf, ["apply", "-no-color"], { cwd: work, stdio: ["pipe", "pipe", "pipe"] });
let aOut = "";
a.stdout.on("data", (d) => { aOut += d.toString(); });
a.stderr.on("data", (d) => { aOut += d.toString(); });
await waitFor(() => aOut.includes("Do you want to perform these actions"), 60000, "the confirmation prompt");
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
console.log(aOut.trim());

console.log("");
console.log("=== step 5: plan succeeds again after the lock is released");
const c = run(["plan", "-input=false", "-no-color", "-lock-timeout=0s"]);
console.log(c.out.trim().split("\n").slice(-3).join("\n"));

const ok = lockError && c.code === 0;
console.log("");
console.log(`RESULT: ${ok ? "PASS" : "FAIL"} lock_conflict=${lockError} release_plan_exit=${c.code}`);
rmSync(work, { recursive: true, force: true });
process.exit(ok ? 0 : 1);