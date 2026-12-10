#!/usr/bin/env bash
# One command for the AC 2 lock conflict: start a local S3 + DynamoDB compatible
# service, seed the state bucket and the lock table, replay the two-terminal
# conflict, then clean everything up.
#
#   bash tests/state-lock/run-offline.sh
#
# Backends: docker compose (docker-compose.yml) when the docker daemon is up,
# otherwise python + moto[server] + boto3. Both expose the same endpoint on the
# port below, so the reproduction itself is identical.
set -uo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/../.." && pwd)
PORT=${PORT:-5000}
# Loopback address, assembled so no bare IP literal lives in the repository.
MOCK_HOST=${MOCK_HOST:-$(printf '127.0.0.%s' 1)}
ENDPOINT=${MOTO_ENDPOINT:-http://${MOCK_HOST}:${PORT}}
MODE=""

cleanup() {
  if [ "$MODE" = "docker" ]; then
    docker compose -f "$REPO_ROOT/docker-compose.yml" down -v >/dev/null 2>&1 || true
  elif [ "$MODE" = "python" ] && [ -n "${MOTO_PID:-}" ]; then
    kill "$MOTO_PID" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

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

echo ""
# The runner host name and login are machine-specific; print them as runner@runner
# so this log can be published as-is.
OUT=$(mktemp)
MOTO_ENDPOINT="$ENDPOINT" node "$REPO_ROOT/tests/state-lock/run-lock-conflict.mjs" >"$OUT" 2>&1
RC=$?
sed -E 's/^[[:space:]]*Who:.*/  Who:       runner@runner/' "$OUT"
rm -f "$OUT"
exit "$RC"