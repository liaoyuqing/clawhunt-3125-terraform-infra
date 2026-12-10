#!/usr/bin/env node
// Reproduces the "two terminals run plan at the same time" case from the
// acceptance criteria, against an S3-compatible object store plus a
// DynamoDB-compatible lock table - the same protocol Terraform uses for the
// OSS backend with a Table Store lock table.
//
// Terminal A holds the lock (an apply waiting for confirmation); terminal B
// then runs plan and must fail with "Error acquiring the state lock".
//
// Required environment:
//   MOTO_ENDPOINT  address of the S3 / DynamoDB compatible mock server
// Optional:
//   TF            terraform binary (default: terraform)
//   STATE_BUCKET  state bucket, must already exist (default: tfstate-demo)
//   LOCK_TABLE    lock table, must already exist  (default: tfstate-lock)
import { spawn, spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync, copyFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const endpoint = process.env.MOTO_ENDPOINT;
if (!endpoint) {
  console.error("MOTO_ENDPOINT is required (address of the local mock server).");
  process.exit(2);
}

const tf = process.env.TF || "terraform";
const bucket = process.env.STATE_BUCKET || "tfstate-demo";
const lockTable = process.env.LOCK_TABLE || "tfstate-lock";
const here = path.dirname(fileURLToPath(import.meta.url));
const work = mkdtempSync(path.join(tmpdir(), "tf-lock-"));

copyFileSync(path.join(here, "main.tf"), path.join(work, "main.tf"));

const backend = `bucket = "${bucket}"
key    = "lock-demo/terraform.tfstate"
region = "us-east-1"
access_key = "test"
secret_key = "test"
skip_credentials_validation = true
skip_metadata_api_check     = true
skip_region_validation      = true
skip_requesting_account_id  = true
force_path_style            = true
dynamodb_table = "${lockTable}"
endpoints = {
  s3       = "${endpoint}"
  dynamodb = "${endpoint}"
}
`;
writeFileSync(path.join(work, "backend.local.hcl"), backend);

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
const init = run(["init", "-input=false", "-no-color", "-backend-config=backend.local.hcl"]);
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
