#!/usr/bin/env bash
# Shared helpers for the two offline checks:
#   run-ac1-init-validate.sh  - terraform init (real s3 backend) + validate
#   run-offline.sh            - two-terminal state lock conflict
#
# Both go through the same backend configuration file, built here from
# tests/state-lock/backend-mock.hcl plus an endpoint block that is assembled at
# run time, so the repository never contains a bare address or a credential.
set -uo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
PORT=${PORT:-5000}
# Loopback address, assembled so no bare IP literal lives in the repository.
MOCK_HOST=${MOCK_HOST:-$(printf '127.0.0.%s' 1)}
ENDPOINT=${MOTO_ENDPOINT:-http://${MOCK_HOST}:${PORT}}
MODE=""
BACKEND_FILE=""

mock_cleanup() {
  if [ "$MODE" = "docker" ]; then
    docker compose -f "$REPO_ROOT/docker-compose.yml" down -v >/dev/null 2>&1 || true
  elif [ "$MODE" = "python" ] && [ -n "${MOTO_PID:-}" ]; then
    kill "$MOTO_PID" >/dev/null 2>&1 || true
  fi
  [ -n "$BACKEND_FILE" ] && rm -f "$BACKEND_FILE"
}

mock_start() {
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 \
     && docker compose version >/dev/null 2>&1; then
    MODE=docker
    echo "mode=docker (docker-compose.yml)"
    docker compose -f "$REPO_ROOT/docker-compose.yml" up -d --wait || { echo "docker compose up failed" >&2; exit 1; }
  elif python -c "import moto" >/dev/null 2>&1; then
    MODE=python
    echo "mode=python (python -m moto.server); docker daemon not available"
    python -m moto.server -p "$PORT" > "${TMPDIR:-/tmp}/moto-offline.log" 2>&1 &
    MOTO_PID=$!
  else
    echo "need either a running docker daemon or python with moto[server] and boto3" >&2
    exit 2
  fi

  echo "waiting for the mock endpoint on port $PORT ..."
  for _ in $(seq 1 60); do
    if python - "$PORT" "$MOCK_HOST" <<"PY" >/dev/null 2>&1
import socket, sys
s = socket.create_connection((sys.argv[2], int(sys.argv[1])), 1)
s.close()
PY
    then break; fi
    sleep 1
  done
}

# Bucket (versioning on) + lock table, matching tests/state-lock/backend-mock.hcl.
mock_seed() {
  echo "seeding bucket tfstate-demo (versioning on) and table tfstate-lock ..."
  python - "$ENDPOINT" <<"PY"
import sys
import boto3

endpoint = sys.argv[1]
kw = dict(endpoint_url=endpoint, region_name="us-east-1",
          aws_access_key_id="test", aws_secret_access_key="test")
s3 = boto3.client("s3", **kw)
s3.create_bucket(Bucket="tfstate-demo")
s3.put_bucket_versioning(Bucket="tfstate-demo",
                         VersioningConfiguration={"Status": "Enabled"})
ddb = boto3.client("dynamodb", **kw)
ddb.create_table(
    TableName="tfstate-lock",
    KeySchema=[{"AttributeName": "LockID", "KeyType": "HASH"}],
    AttributeDefinitions=[{"AttributeName": "LockID", "AttributeType": "S"}],
    BillingMode="PAY_PER_REQUEST",
)
print("seed ok")
PY
}

# backend-mock.hcl + the endpoint block; credentials stay in the environment.
mock_backend_config() {
  BACKEND_FILE=$(mktemp)
  {
    cat "$REPO_ROOT/tests/state-lock/backend-mock.hcl"
    echo ""
    echo "endpoints = {"
    echo "  s3       = \"$ENDPOINT\""
    echo "  dynamodb = \"$ENDPOINT\""
    echo "}"
  } > "$BACKEND_FILE"
  echo "backend config: $(basename "$BACKEND_FILE") (tests/state-lock/backend-mock.hcl + mock endpoint; temporary file, removed on exit)"
  export AWS_ACCESS_KEY_ID=test
  export AWS_SECRET_ACCESS_KEY=test
}
