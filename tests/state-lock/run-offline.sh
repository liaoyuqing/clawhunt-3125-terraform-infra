#!/usr/bin/env bash
# One command for the AC 2 lock conflict: start a local S3 + DynamoDB compatible
# service, seed the state bucket and the lock table, replay the two-terminal
# conflict, then clean everything up.
#
#   bash tests/state-lock/run-offline.sh
#
# The backend configuration is built from tests/state-lock/backend-mock.hcl plus
# the mock endpoint, and that single file is what init, terminal A and terminal B
# all receive - the same native "s3" backend code path as envs/<env>.
#
# Backends: docker compose (docker-compose.yml) when the docker daemon is up,
# otherwise python + moto[server] + boto3.
set -uo pipefail

source "$(dirname "$0")/mock-env.sh"

trap mock_cleanup EXIT

mock_start
mock_seed
mock_backend_config

echo ""
# The runner host name and login are machine-specific; print them as runner@runner
# so this log can be published as-is.
OUT=$(mktemp)
BACKEND_CONFIG="$BACKEND_FILE" node "$REPO_ROOT/tests/state-lock/run-lock-conflict.mjs" >"$OUT" 2>&1
RC=$?
sed -E 's/^[[:space:]]*Who:.*/  Who:       runner@runner/' "$OUT"
rm -f "$OUT"
exit "$RC"
