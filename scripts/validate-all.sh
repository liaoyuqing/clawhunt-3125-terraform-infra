#!/usr/bin/env bash
# terraform init (no backend) + validate for every module, environment and bootstrap.
set -uo pipefail
REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
TF=${TF:-terraform}
ok=0
fail=0

echo "terraform=$($TF version | head -1)"
echo ""

for dir in "$REPO_ROOT"/modules/*/ "$REPO_ROOT"/envs/*/ "$REPO_ROOT"/bootstrap/; do
  rel=${dir#"$REPO_ROOT"/}
  rel=${rel%/}
  if out=$( (cd "$dir" && "$TF" init -input=false -backend=false -no-color > /dev/null 2>&1 && "$TF" validate -no-color 2>&1) ); then
    ok=$((ok + 1))
    echo "[OK  ] $rel - $(printf "%s\n" "$out" | grep -m1 "Success" || echo ok)"
  else
    fail=$((fail + 1))
    echo "[FAIL] $rel"
    printf "%s\n" "$out" | tail -6 | sed "s/^/       /"
  fi
done

echo ""
echo "validated=$ok failed=$fail"
[ "$fail" -eq 0 ]
