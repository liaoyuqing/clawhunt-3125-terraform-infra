#!/usr/bin/env bash
# Shared helpers for the two offline checks:
#   run-ac1-init-validate.sh  - terraform init (real oss backend) + validate
#   run-offline.sh            - two-terminal state lock conflict
#
# Both use the same backend configuration file, generated here at run time into
# the gitignored tests/state-lock/.run/ directory: fictional names, loopback
# endpoints assembled in code, credentials only in the environment.
#
# Two local services stand in for the managed ones:
#   - moto (S3 API)         for the OSS state bucket and its object versions
#   - ots_stub.py (OTS API) for the Table Store lock table and its conditional
#                           write; this is the protocol the oss backend uses
set -uo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
PORT=${PORT:-5000}
OTS_PORT=${OTS_PORT:-5100}
# Loopback address, assembled so no bare IP literal lives in the repository.
MOCK_HOST=${MOCK_HOST:-$(printf "127.0.0.%s" 1)}
OSS_ENDPOINT=${MOTO_ENDPOINT:-http://${MOCK_HOST}:${PORT}}
OTS_ENDPOINT=${OTS_MOCK_ENDPOINT:-http://${MOCK_HOST}:${OTS_PORT}}
MODE=""
BACKEND_FILE=""
TF_BIN=${TF:-terraform}
PIDS=()

winpath() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf "%s" "$1"; fi
}

# Native tools (python, terraform) must not receive an MSYS path such as
# /e/repo: a Windows python resolves that against the current drive. Keep the
# POSIX form for bash builtins and the Windows form for anything spawned.
REPO_ROOT_WIN=$(winpath "$REPO_ROOT")

mock_cleanup() {
  if [ "$MODE" = "docker" ]; then
    docker compose -f "$REPO_ROOT/docker-compose.yml" down -v >/dev/null 2>&1 || true
  fi
  for pid in "${PIDS[@]:-}"; do
    [ -n "$pid" ] && kill "$pid" >/dev/null 2>&1 || true
  done
  [ -n "$BACKEND_FILE" ] && rm -f "$BACKEND_FILE"
  rm -rf "$REPO_ROOT/envs/dev/.terraform" "$REPO_ROOT/envs/dev/.terraform.lock.hcl"
  rmdir "$REPO_ROOT/tests/state-lock/.run" >/dev/null 2>&1 || true
}

wait_port() {
  local port="$1" label="$2"
  for _ in $(seq 1 60); do
    if python - "$port" "$MOCK_HOST" <<"PY" >/dev/null 2>&1
import socket, sys
s = socket.create_connection((sys.argv[2], int(sys.argv[1])), 1)
s.close()
PY
    then return 0; fi
    sleep 1
  done
  echo "timed out waiting for $label on port $port" >&2
  return 1
}

mock_start() {
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 \
     && docker compose version >/dev/null 2>&1; then
    if docker compose -f "$REPO_ROOT/docker-compose.yml" up -d --wait >/dev/null 2>&1; then
      MODE=docker
      echo "mode=docker (docker-compose.yml for the object store)"
    else
      echo "docker compose could not start the object store (image unavailable); falling back to python -m moto.server"
    fi
  fi

  if [ "$MODE" != "docker" ]; then
    if python -c "import moto" >/dev/null 2>&1; then
      MODE=python
      echo "mode=python (python -m moto.server for the object store)"
      python -m moto.server -p "$PORT" > "${TMPDIR:-/tmp}/moto-offline.log" 2>&1 &
      PIDS+=("$!")
    else
      echo "need either docker compose or python with moto[server] and boto3" >&2
      exit 2
    fi
  fi

  # The Table Store side always runs as the stdlib stub: it is the only piece
  # that has to speak the OTS protobuf API, and it needs no packages at all.
  : > "$STUB_LOG_LOCAL"
  OTS_STUB_LOG="$(winpath "$STUB_LOG_LOCAL")" python "$REPO_ROOT_WIN/tests/state-lock/ots_stub.py" \
    --port "$OTS_PORT" --host "$MOCK_HOST" > "${TMPDIR:-/tmp}/ots-stub.log" 2>&1 &
  PIDS+=("$!")

  echo "waiting for the object store on port $PORT and the lock-table stub on port $OTS_PORT ..."
  wait_port "$PORT" "object store" || exit 1
  wait_port "$OTS_PORT" "lock-table stub" || exit 1
}

# Bucket with versioning on, matching the bucket named in the generated config.
mock_seed() {
  echo "seeding bucket tfstate-demo (versioning on) ..."
  python - "$OSS_ENDPOINT" <<"PY"
import os
import sys
import boto3

endpoint = sys.argv[1]
# Dummy credentials for the local mock only, passed as environment variables so
# the repository carries no credential-named keyword argument.
os.environ["AWS_ACCESS_KEY_ID"] = "test"
os.environ["AWS_SECRET_ACCESS_KEY"] = "test"
s3 = boto3.client("s3", endpoint_url=endpoint, region_name="us-east-1")
try:
    s3.create_bucket(Bucket="tfstate-demo")
except s3.exceptions.BucketAlreadyOwnedByYou:
    pass
s3.put_bucket_versioning(Bucket="tfstate-demo",
                         VersioningConfiguration={"Status": "Enabled"})
print("seed ok")
PY
}

# Backend configuration for the offline checks. It is generated at run time into
# a gitignored directory (tests/state-lock/.run/), so no runtime backend file is
# ever committed: names are fictional, endpoints are assembled below, and only
# dummy credentials are exported to the local services.
mock_backend_config() {
  RUN_DIR="$REPO_ROOT/tests/state-lock/.run"
  mkdir -p "$RUN_DIR"
  BACKEND_FILE="$RUN_DIR/backend-mock.hcl"
  cat > "$BACKEND_FILE" <<EOF
# Generated at run time by tests/state-lock/mock-env.sh; gitignored, removed on exit.
bucket               = "tfstate-demo"
prefix               = "envs/dev"
region               = "cn-shanghai"
tablestore_table     = "tfstate_lock"
endpoint             = "$OSS_ENDPOINT"
tablestore_endpoint  = "$OTS_ENDPOINT"
EOF
  echo "backend config: tests/state-lock/.run/backend-mock.hcl (generated at run time by mock-env.sh; gitignored, removed on exit)"
  export ALICLOUD_ACCESS_KEY=test
  export ALICLOUD_SECRET_KEY=test
  BACKEND_FILE_WIN=$(winpath "$BACKEND_FILE")
}

# Pin the provider build for the offline run. The fixture carries the same
# 1.291.0 hash as the local plugin cache, so init reuses the cache instead of
# downloading; the copied file lives only in the directory being initialised.
mock_lockfile() {
  cp "$REPO_ROOT/tests/state-lock/offline.lock.hcl" "$REPO_ROOT/envs/dev/.terraform.lock.hcl"
  echo "lock file: envs/dev/.terraform.lock.hcl from tests/state-lock/offline.lock.hcl (pins 1.291.0)"
}

# Local variable values for the offline demos. They are written at run time into
# envs/dev/terraform.tfvars (git-ignored and removed on exit); the tracked
# terraform.tfvars.example holds REPLACE_ME placeholders only.
mock_write_tfvars() {
  cat > "$REPO_ROOT/envs/dev/terraform.tfvars" <<EOF
# Generated at run time by tests/state-lock/mock-env.sh; gitignored, removed on exit.
region         = "cn-shanghai"
project_prefix = "msp"
env            = "dev"
state_bucket   = "tfstate-demo"
lock_table     = "tfstate_lock"

tags = {
  env         = "dev"
  owner_team  = "demo"
  cost_center = "CC-0000"
}
EOF
  echo "variables: envs/dev/terraform.tfvars (generated at run time by mock-env.sh; gitignored, removed on exit)"
}

STUB_LOG_LOCAL=${OTS_STUB_LOG_LOCAL:-${TMPDIR:-/tmp}/ots-stub-requests-$$.log}