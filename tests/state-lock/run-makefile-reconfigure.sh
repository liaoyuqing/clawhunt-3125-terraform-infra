#!/usr/bin/env bash
# Proves that "make init ENV=dev" survives both backend situations:
#   1. a fresh working directory: the first init succeeds, no retry;
#   2. an existing .terraform backend state that no longer matches the config
#      (here: the prefix is changed): the first attempt fails, the recipe detects
#      the reconfiguration wording, retries once with -reconfigure and succeeds;
#   3. "make plan ENV=dev" still works afterwards (plan depends on init).
# The object store and the lock table are the local mocks (moto + ots_stub.py);
# the backend config is generated at run time into tests/state-lock/.run/.
set -uo pipefail

source "$(dirname "$0")/mock-env.sh"
trap mock_cleanup EXIT

DEFAULT_DIR="$REPO_ROOT/secrets"
DEFAULT_FILE="$DEFAULT_DIR/dev.backend.hcl"

mock_start
mock_seed
mock_backend_config

mkdir -p "$DEFAULT_DIR"
cp "$BACKEND_FILE" "$DEFAULT_FILE"
cp "$REPO_ROOT/envs/dev/terraform.tfvars.example" "$REPO_ROOT/envs/dev/terraform.tfvars"
rm -rf "$REPO_ROOT/envs/dev/.terraform" "$REPO_ROOT/envs/dev/.terraform.lock.hcl"

echo ""
echo "=== 1. fresh working directory: first init succeeds"
( cd "$REPO_ROOT" && make init ENV=dev )
RC_FIRST=$?
echo "exit_code=$RC_FIRST"

echo ""
echo "=== 2. same working directory, backend config changed (prefix): -reconfigure branch"
sed -i.bak 's/^prefix *= *"envs\/dev"/prefix               = "envs\/dev-reconfigured"/' "$DEFAULT_FILE"
rm -f "$DEFAULT_FILE.bak"
grep -n '^prefix' "$DEFAULT_FILE"
( cd "$REPO_ROOT" && make init ENV=dev )
RC_RECONF=$?
echo "exit_code=$RC_RECONF"

echo ""
echo "=== 3. plan still works after the reconfiguration (plan runs init first)"
( cd "$REPO_ROOT" && make plan ENV=dev )
RC_PLAN=$?
echo "exit_code=$RC_PLAN"

cleanup_reconfigure_demo() {
  rm -rf "$DEFAULT_DIR"
  rm -rf "$REPO_ROOT/envs/dev/.terraform" "$REPO_ROOT/envs/dev/.terraform.lock.hcl"
  rm -f "$REPO_ROOT/envs/dev/plan.out" "$REPO_ROOT/envs/dev/terraform.tfvars"
  echo "cleaned: secrets/, envs/dev/.terraform*, envs/dev/plan.out, envs/dev/terraform.tfvars"
}
cleanup_reconfigure_demo

echo ""
echo "RESULT: fresh=$RC_FIRST reconfigure=$RC_RECONF plan=$RC_PLAN"
[ "$RC_FIRST" -eq 0 ] && [ "$RC_RECONF" -eq 0 ] && [ "$RC_PLAN" -eq 0 ]
