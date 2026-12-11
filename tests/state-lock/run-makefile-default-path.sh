#!/usr/bin/env bash
# Proves the Makefile default backend-config path end to end:
#   1. when the default file is missing, "make init ENV=prod" creates it from
#      docs/backend-config.example.hcl and refuses to init until REPLACE_ME is filled;
#   2. when it exists (here: the mock endpoints), plain "make init/plan/apply ENV=dev"
#      runs with no extra variables;
#   3. "make apply" still refuses when plan.out is absent.
# The object store and the lock table are the local mocks (moto + ots_stub.py).
set -uo pipefail

source "$(dirname "$0")/mock-env.sh"
trap mock_cleanup EXIT

DEFAULT_DIR="$REPO_ROOT/secrets"
DEFAULT_FILE="$DEFAULT_DIR/dev.backend.hcl"

mock_start
mock_seed
mock_backend_config

echo ""
echo "=== 1. default config missing: guidance from the template, then a clear refusal"
rm -f "$DEFAULT_DIR/prod.backend.hcl"
( cd "$REPO_ROOT" && make init ENV=prod )
RC_GUIDE=$?
echo "exit_code=$RC_GUIDE"
rm -f "$DEFAULT_DIR/prod.backend.hcl"

echo ""
echo "=== 2. default config present (mock endpoints): make init ENV=dev, no extra variables"
mkdir -p "$DEFAULT_DIR"
cp "$BACKEND_FILE" "$DEFAULT_FILE"
( cd "$REPO_ROOT" && make init ENV=dev )
RC_INIT=$?
echo "exit_code=$RC_INIT"

echo ""
echo "=== 3. local values: envs/dev/terraform.tfvars (git-ignored) from the example"
cp "$REPO_ROOT/envs/dev/terraform.tfvars.example" "$REPO_ROOT/envs/dev/terraform.tfvars"
echo ""
echo "=== 4. make plan ENV=dev (the plan target initialises the backend first)"
( cd "$REPO_ROOT" && make plan ENV=dev )
RC_PLAN=$?
echo "exit_code=$RC_PLAN"

echo ""
echo "=== 5. make apply ENV=dev still consumes the saved plan.out"
( cd "$REPO_ROOT" && make apply ENV=dev )
RC_APPLY=$?
echo "exit_code=$RC_APPLY"

echo ""
echo "=== 6. without plan.out, apply is still refused"
rm -f "$REPO_ROOT/envs/dev/plan.out"
( cd "$REPO_ROOT" && make apply ENV=dev )
RC_NOPLAN=$?
echo "exit_code=$RC_NOPLAN"

# Leave the working tree as found: the backend config, the provider cache and the
# saved plan are all local artifacts that .gitignore already covers.
cleanup_makefile_demo() {
  rm -rf "$DEFAULT_DIR"
  rm -rf "$REPO_ROOT/envs/dev/.terraform" "$REPO_ROOT/envs/dev/.terraform.lock.hcl"
  rm -f "$REPO_ROOT/envs/dev/plan.out" "$REPO_ROOT/envs/dev/terraform.tfvars"
  echo "cleaned: secrets/, envs/dev/.terraform*, envs/dev/plan.out, envs/dev/terraform.tfvars"
}
cleanup_makefile_demo

echo ""
echo "RESULT: guide=$RC_GUIDE init=$RC_INIT plan=$RC_PLAN apply=$RC_APPLY no_plan=$RC_NOPLAN"
[ "$RC_GUIDE" -eq 2 ] && [ "$RC_INIT" -eq 0 ] && [ "$RC_PLAN" -eq 0 ] && [ "$RC_APPLY" -eq 0 ] && [ "$RC_NOPLAN" -eq 2 ]