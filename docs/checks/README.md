# docs/checks

Raw output of every command used to validate this repository. Each file starts
with the exact command that produced it, so a reviewer can re-run it.

| File | Command | What it proves |
| --- | --- | --- |
| `ac1-init-validate.log` | `terraform -chdir=envs/dev init -backend=false` / `validate` | init and validate both exit 0 |
| `ac1-validate-all.log` | `bash scripts/validate-all.sh` | 8 modules + 3 environments + bootstrap validate |
| `ac1-variable-validation.log` | `bash scripts/check-variable-validation.sh dev` | 1 positive and 11 negative input cases |
| `lock-offline.log` | `bash tests/state-lock/run-offline.sh` | one command: mock, two-terminal conflict, `Error acquiring the state lock`, PASS |
| `ac3-secrets.log` | `bash scripts/check-secrets.sh` | no AccessKey, correct `.gitignore` coverage |
| `bootstrap-prevent-destroy.log` | `grep -n prevent_destroy bootstrap/*.tf` | state bucket and lock table both carry `prevent_destroy` |
| `makefile.log` | `make help` / `validate` / `apply` | apply refuses without a fresh plan.out |

`run-offline.sh` prints the machine-specific runner name in the `Lock Info`
block as `runner@runner`; everything else is verbatim output.