# docs/checks

Raw output of every command used to validate this repository. Each file starts
with the exact command that produced it, so a reviewer can re-run it.

| File | Command | What it proves |
| --- | --- | --- |
| `terraform-binary.log` | `sha256sum -c` on the downloaded release archive | the terraform binary is the official release, checksum verified |
| `ac1-init-validate.log` | `bash tests/state-lock/run-ac1-init-validate.sh` | real `oss` backend init (`Successfully configured the backend "oss"!`) and `validate` (`Success!`), both exit 0 |
| `ac1-validate-all.log` | `bash scripts/validate-all.sh` | 8 modules + 3 environments + bootstrap validate |
| `ac1-variable-validation.log` | `bash scripts/check-variable-validation.sh dev` | 1 positive and 11 negative input cases |
| `ac2-lock-conflict-ots.log` | `bash tests/state-lock/run-offline.sh` | same backend: two-terminal conflict, `Error acquiring the state lock` with `OTSConditionCheckFailException`, PASS |
| `ac3-secrets.log` | `bash scripts/check-secrets.sh` | no AccessKey, correct `.gitignore` coverage |
| `bootstrap-prevent-destroy.log` | `grep -n prevent_destroy bootstrap/*.tf` | state bucket and lock table both carry `prevent_destroy` |
| `makefile.log` | `make help` / `validate` / `apply` | apply refuses without a fresh plan.out; init refuses without BACKEND_CONFIG |

`run-offline.sh` prints the machine-specific runner name in the `Lock Info`
block as `runner@runner`; everything else is verbatim output. The `-backend-config`
paths printed in the logs are temporary files created by `mock-env.sh`.