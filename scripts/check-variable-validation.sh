#!/usr/bin/env bash
# Positive and negative checks for the input validation rules of envs/<env>.
#
# Runs terraform plan against a throwaway copy of the repository, so the real
# environment directories, state store and cloud account are never touched.
#
# Usage: bash scripts/check-variable-validation.sh [dev|test|prod]
set -uo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
TF=${TF:-terraform}
ENV=${1:-dev}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cp -R "$REPO_ROOT/." "$WORK/repo"
find "$WORK/repo" -type d -name .terraform -prune -exec rm -rf {} + 2>/dev/null
find "$WORK/repo" -name plan.out -delete 2>/dev/null

ENV_DIR="$WORK/repo/envs/$ENV"
# Swap the remote backend for a local one so plan runs without cloud credentials.
printf 'terraform {\n  backend "local" {}\n}\n' > "$ENV_DIR/backend.tf"
# The tracked *.tfvars.example holds REPLACE_ME only; plan needs concrete values,
# so the throwaway copy gets fictional demo values instead (nothing is uploaded).
cat > "$ENV_DIR/terraform.tfvars" <<EOF
region         = "cn-shanghai"
project_prefix = "msp"
env            = "$ENV"
state_bucket   = "tfstate-demo"
lock_table     = "tfstate_lock"

tags = {
  env         = "$ENV"
  owner_team  = "demo"
  cost_center = "CC-0000"
}
EOF

echo "env=$ENV (plan runs in a throwaway copy of envs/$ENV) terraform=$($TF version | head -1)"
if ! (cd "$ENV_DIR" && "$TF" init -input=false -no-color > /dev/null); then
  echo "init failed in the temporary copy, aborting"
  exit 1
fi

pass=0
fail=0

run_case() {
  label="$1"; expect="$2"; pattern="$3"; shift 3
  out=$(cd "$ENV_DIR" && "$TF" plan -input=false -lock=false -no-color "$@" 2>&1)
  rc=$?
  if [ "$expect" = "ok" ]; then
    if [ "$rc" -eq 0 ]; then
      pass=$((pass + 1)); echo "[PASS] $label - accepted"
    else
      fail=$((fail + 1)); echo "[FAIL] $label - expected exit 0, got $rc"
      printf "%s\n" "$out" | tail -6 | sed "s/^/    /"
    fi
    return
  fi
  if [ "$rc" -ne 0 ] && printf "%s" "$out" | grep -q "Invalid value for variable" \
     && printf "%s" "$out" | grep -qF "$pattern"; then
    pass=$((pass + 1)); echo "[PASS] $label - rejected: $pattern"
    printf "%s\n" "$out" | grep -A5 "Error: Invalid value for variable" | head -8 | sed "s/^/    /"
  else
    fail=$((fail + 1)); echo "[FAIL] $label - wanted exit!=0 and message \"$pattern\", got exit $rc"
    printf "%s\n" "$out" | tail -8 | sed "s/^/    /"
  fi
}

# Baseline: the shipped example values must plan cleanly.
run_case "baseline generated demo terraform.tfvars" ok ""

# One case per rule, each straddling the boundary from the legal side.
run_case "env=staging" err "env must be one of dev, test or prod" -var 'env=staging'
run_case "env=DEV (case sensitive)" err "env must be one of dev, test or prod" -var 'env=DEV'
run_case "region=shanghai (missing the cn-/ap- prefix)" err "region must be a full region id" -var 'region=shanghai'
run_case "region=cn-shanghai-5x (zone suffix is one digit)" err "region must be a full region id" -var 'region=cn-shanghai-5x'
run_case "project_prefix=9msp (must start with a letter)" err "project_prefix must be 2-20 characters" -var 'project_prefix=9msp'
run_case "project_prefix=thisprefixiswaytoolong (21 chars)" err "project_prefix must be 2-20 characters" -var 'project_prefix=thisprefixiswaytoolong'
run_case "state_bucket=AB (uppercase)" err "state_bucket must be 3-63 characters" -var 'state_bucket=AB'
run_case "lock_table=lock-table (hyphen not allowed)" err "lock_table must be 3-255 characters" -var 'lock_table=lock-table'
run_case "tags without cost_center" err "tags must contain a non-empty value" -var 'tags={env="dev",owner_team="platform-infra"}'
run_case "tags with blank owner_team" err "tags must contain a non-empty value" -var 'tags={env="dev",owner_team=" ",cost_center="CC-1001"}'
run_case "tags[env]=test while env=dev" err "must equal var.env" -var 'tags={env="test",owner_team="platform-infra",cost_center="CC-1001"}'

echo ""
echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
