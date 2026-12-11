#!/usr/bin/env bash
# AC 1 against the real backend block: envs/dev/backend.tf declares the native
# "oss" backend, and this script initialises exactly that backend with a
# -backend-config file generated at run time into tests/state-lock/.run/, then
# runs validate.
#
#   bash tests/state-lock/run-ac1-init-validate.sh
#
# The mock only stands in for the object store and the Table Store endpoints; the
# backend type, the command and the code path are the ones the environments use.
# Credentials come from the environment (dummy values for the mock).
set -uo pipefail

source "$(dirname "$0")/mock-env.sh"

trap mock_cleanup EXIT

mock_start
mock_seed
mock_backend_config
mock_lockfile

TF_BIN=${TF:-terraform}

echo ""
echo "\$ terraform -chdir=envs/dev init -input=false -no-color -backend-config=<temporary file>"
"$TF_BIN" -chdir=envs/dev init -input=false -no-color -backend-config="$BACKEND_FILE_WIN"
RC_INIT=$?
echo "exit_code=$RC_INIT"

echo ""
echo "\$ terraform -chdir=envs/dev validate -no-color"
"$TF_BIN" -chdir=envs/dev validate -no-color
RC_VALIDATE=$?
echo "exit_code=$RC_VALIDATE"

echo ""
echo "RESULT: init=$RC_INIT validate=$RC_VALIDATE"
[ "$RC_INIT" -eq 0 ] && [ "$RC_VALIDATE" -eq 0 ]