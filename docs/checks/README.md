# docs/checks

Raw output of every command used to validate this repository. Each file starts
with the exact command that produced it, so a reviewer can re-run it.

| File | Command | What it proves |
| --- | --- | --- |
| `terraform-binary.log` | `sha256sum -c` on the downloaded release archive | the terraform binary is the official release, checksum verified |
| `ac1-init-validate.log` | `make ac1-demo ENV=dev` | real `oss` backend init (`Successfully configured the backend "oss"!`) and `validate` (`Success!`), both exit 0 |
| `ac1-oss-builtin.log` | `terraform init` on a dir with only `backend "oss" {}` (1.6.6 and 1.9.8) | `oss` is a builtin backend: no plugin download, core reports `Error: "bucket": required field is not set` |
| `ac1-oss-builtin-strings.log` | symbol scan of the terraform binary | the builtin backend carries `tablestore_endpoint` / `tablestore_table` / `ALICLOUD_ACCESS_KEY` / `x-ots-accesskeyid` |
| `ac1-validate-all.log` | `bash scripts/validate-all.sh` | 8 modules + 3 environments + bootstrap validate |
| `ac1-variable-validation.log` | `bash scripts/check-variable-validation.sh dev` | 1 positive and 11 negative input cases |
| `ac2-lock-conflict-ots.log` | `make lock-demo` | same backend: two-terminal conflict, `Error acquiring the state lock` with `OTSConditionCheckFailException`, PASS |
| `ac2-ots-vs-no-ots.log` | same plan with and without `tablestore_*` in the backend config | without them: init/plan exit 0 and zero `PutRow`; with them: one `PutRow` — the lock goes through OTS |
| `ac3-secrets.log` | `bash scripts/check-secrets.sh` | no AccessKey, correct `.gitignore` coverage |
| `bootstrap-prevent-destroy.log` | `grep -n prevent_destroy bootstrap/*.tf` | state bucket and lock table both carry `prevent_destroy` |
| `makefile.log` | `make help` / `-n ac1-demo` / `-n lock-demo` / `fmt` / `validate` / `apply` | demo targets wired; apply refuses without a fresh plan.out |
| `makefile-default-path.log` | `bash tests/state-lock/run-makefile-default-path.sh` | default BACKEND_CONFIG path works: template guidance, refusal of unfilled values, then plain `make init/plan/apply ENV=dev` against the mock backend |

`run-offline.sh` prints the machine-specific runner name in the `Lock Info`
block as `runner@runner`; everything else is verbatim output. The `-backend-config`
paths printed in the logs are temporary files created by `mock-env.sh`.