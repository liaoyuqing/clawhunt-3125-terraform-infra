# tests/state-lock

Offline checks for the two things that need a live backend: `terraform init` against
the declared backend, and the "two terminals plan at the same time" lock conflict.

Both use the backend the environments use - the native `oss` backend declared by
`envs/<env>/backend.tf` - pointed at two local services:

| Local service | Stands in for | How |
| --- | --- | --- |
| `moto` | the OSS state bucket | S3 API; docker compose when the daemon and image are available, otherwise `python -m moto.server` |
| `ots_stub.py` | the Table Store lock table | the OTS HTTP API over protobuf, implemented with the standard library only |

The backend type, the commands, the conditional write and the error code are the
production ones; only the two endpoints differ.

## Prerequisites

- `terraform` >= 1.6 on PATH (or point `TF` at the binary)
- the provider build in a local plugin cache and `TF_PLUGIN_CACHE_DIR` pointing at it
  (or a registry download, in which case `tests/state-lock/offline.lock.hcl` still pins the version)
- `node` >= 18
- `python` 3.8+; `moto[server]` and `boto3` only for the object store
  (`pip install "moto[server]" boto3`), the OTS stub needs no package at all
- optional: a running docker daemon with `motoserver/moto` available

## Files

| File | Role |
| --- | --- |
| `mock-env.sh` | starts both services, seeds the bucket, generates the `-backend-config` file into the gitignored `tests/state-lock/.run/`, copies the provider lock fixture, writes the demo `terraform.tfvars`, exports dummy credentials |
| `offline.lock.hcl` | test fixture pinning the provider build (aliyun/alicloud 1.291.0) that the local plugin cache serves; copied into the directory being initialised and removed again, so the offline checks need no registry download |
| `ots_stub.py` | Table Store protocol stub: DescribeTable / GetRow / PutRow / DeleteRow with the conditional write the lock relies on |
| `main.tf` | one-resource stack with an empty `backend "oss" {}` block |
| `run-ac1-init-validate.sh` | `init -backend-config=<mock>` + `validate`, both must exit 0 |
| `run-makefile-default-path.sh` | plain `make init/plan/apply ENV=dev` through the default `secrets/<env>.backend.hcl` |
| `run-makefile-reconfigure.sh` | first init succeeds; after a backend config change init retries with `-reconfigure` |
| `run-offline.sh` | the two-terminal lock conflict |
| `run-lock-conflict.mjs` | the interactive part: A holds the lock at the apply prompt, B fails, A releases |

## Run

```bash
bash tests/state-lock/run-ac1-init-validate.sh
bash tests/state-lock/run-offline.sh
```

`run-ac1-init-validate.sh` prints `Successfully configured the backend "oss"!` and
`Success! The configuration is valid.`, then `RESULT: init=0 validate=0`.
`run-offline.sh` prints five steps and ends with
`RESULT: PASS lock_conflict=true release_plan_exit=0`; terminal B output carries
`Error acquiring the state lock` with `OTSConditionCheckFailException`, and the exit
code is 0 only when the conflict was reproduced and the lock was released cleanly.

Captured runs: `docs/checks/ac1-init-validate.log`,
`docs/checks/ac2-lock-conflict-ots.log`.

The `-backend-config` file is generated at run time into the gitignored
`tests/state-lock/.run/` directory and deleted on exit, so no runtime backend
configuration, endpoint or credential is ever committed. The same file is
passed to `init`, to terminal A and to terminal B - that is what makes the mock run
the same code path as the environments.
