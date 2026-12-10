# tests/state-lock

Offline checks for the two things that need a live backend: `terraform init` against
the declared backend, and the "two terminals plan at the same time" lock conflict.

Both use the backend the environments use - the native `s3` backend declared by
`envs/<env>/backend.tf` - served locally by `moto` (S3-compatible object store +
DynamoDB-compatible lock table). The backend type, the commands and the error
messages are the production ones; only the endpoint differs.

## Prerequisites

- `terraform` >= 1.6 on PATH (or point `TF` at the binary)
- `node` >= 18
- `python` with `moto[server]` and `boto3`: `pip install "moto[server]" boto3`
  (or a running docker daemon; `mock-env.sh` prefers `docker-compose.yml` when available)

## Files

| File | Role |
| --- | --- |
| `mock-env.sh` | starts the mock, seeds bucket + lock table, builds the `-backend-config` file, exports dummy credentials |
| `backend-mock.hcl` | the committed part of that config: bucket, key, region, lock table, `skip_*` flags. No credentials, no address |
| `main.tf` | one-resource stack with an empty `backend "s3" {}` block |
| `run-ac1-init-validate.sh` | `init -backend-config=<mock>` + `validate`, both must exit 0 |
| `run-offline.sh` | the two-terminal lock conflict |
| `run-lock-conflict.mjs` | the interactive part: A holds the lock at the apply prompt, B fails, A releases |

## Run

```bash
bash tests/state-lock/run-ac1-init-validate.sh
bash tests/state-lock/run-offline.sh
```

`run-ac1-init-validate.sh` prints `Successfully configured the backend "s3"` and
`Success! The configuration is valid.`, then `RESULT: init=0 validate=0`.
`run-offline.sh` prints five steps and ends with
`RESULT: PASS lock_conflict=true release_plan_exit=0`; the exit code is 0 only when
the conflict was reproduced and the lock was released cleanly.

Captured runs: `docs/checks/ac1-init-validate.log`,
`docs/checks/ac2-lock-conflict-s3-backend.log`.

The `-backend-config` file is generated into a temporary directory by `mock-env.sh`
and deleted on exit, so no endpoint or credential is ever committed. The same file is
passed to `init`, to terminal A and to terminal B - that is what makes the mock run
the same code path as the environments.
