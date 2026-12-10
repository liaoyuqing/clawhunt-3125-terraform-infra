# docs/checks

Raw output of every command used to validate this repository. Each file starts
with the exact command that produced it, so a reviewer can re-run it.

| File | Command | What it proves |
| --- | --- | --- |
| `ac1-init-validate.log` | `make init-offline` / `terraform validate` in `envs/dev` | init and validate both exit 0 |
| `ac1-validate-all.log` | `bash scripts/validate-all.sh` | 8 modules + 3 environments + bootstrap validate |
| `ac1-variable-validation.log` | `bash scripts/check-variable-validation.sh dev` | 1 positive and 11 negative input cases |
| `ac2-lock-conflict.log` | `node tests/state-lock/run-lock-conflict.mjs` | second runner gets the state lock error |
| `ac3-secrets.log` | `bash scripts/check-secrets.sh` | no AccessKey, correct `.gitignore` coverage |
| `makefile.log` | `make help` / `validate` / `apply` | apply refuses without a fresh plan.out |

The lock log replaces the runner host name and account in the `Lock Info` block
with `runner` before publication; everything else is verbatim output.
