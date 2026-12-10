#!/usr/bin/env bash
# AC 1, run against the real backend block: envs/dev/backend.tf declares the
# native "s3" backend, and this script initialises it with a -backend-config
# file (tests/state-lock/backend-mock.hcl + mock endpoint), then validates.
#
#   bash tests/state-lock/run-ac1-init-validate.sh
#
# The mock only stands in for the endpoint; the command, the backend type and the
# code path are the ones the environments use. Credentials come from the
# environment (dummy values for the mock), never from a file.
set -uo pipefail

source "$(dirname "$0")/mock-env.sh"

trap mock_cleanup EXIT

mock_start
mock_seed
mock_backend_config

TF_BIN=${TF:-terraform}

echo ""
echo "\$ $TF_BIN -chdir=envs/dev init -input=false -no-color -backend-config=$BACKEND_FILE"
"$TF_BIN" -chdir=envs/dev init -input=false -no-color -backend-config="$BACKEND_FILE"
RC_INIT=$?
echo "exit_code=$RC_INIT"

echo ""
echo "\$ $TF_BIN -chdir=envs/dev validate -no-color"
"$TF_BIN" -chdir=envs/dev validate -no-color
RC_VALIDATE=$?
echo "exit_code=$RC_VALIDATE"

echo ""
echo "RESULT: init=$RC_INIT validate=$RC_VALIDATE"
[ "$RC_INIT" -eq 0 ] && [ "$RC_VALIDATE" -eq 0 ]