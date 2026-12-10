#!/usr/bin/env bash
# Repository hygiene gate: no cloud key, token or private key may be committed.
# Exit code 0 means clean; any hit prints the file and line and exits 1.
set -uo pipefail
cd "$(dirname "$0")/.."

hits=0

scan() {
  label="$1"; pattern="$2"
  out=$(grep -rInE \
    --exclude-dir=.git --exclude-dir=.terraform \
    --exclude=check-secrets.sh --exclude=ac3-secrets.log \
    -- "$pattern" . 2>/dev/null)
  if [ -n "$out" ]; then
    echo "[HIT    ] $label"
    printf "%s\n" "$out" | head -5 | sed "s/^/          /"
    hits=$((hits + 1))
  else
    echo "[CLEAN  ] $label"
  fi
}

echo "scanning tracked configuration files (paths below are relative to the repository root)"
echo ""
scan "cloud access key id (LT prefix)"   "LTA[I][0-9A-Za-z]{10,}"
scan "cloud access key id (AK prefix)"   "AK[I]D[0-9A-Za-z]{10,}"
scan "credential assignment literal"   "(access_key|secret_key|password)[[:space:]]*=[[:space:]]*\"[^\"\$]{6,}\""
scan "secret key in an env assignment" "ALICLOUD_SECRET_KEY[[:space:]]*=[[:space:]]*[^\"\$[:space:]]{6,}"
scan "private key block"               "-----BEGIN [A-Z ]*PRIVATE KEY-----"
scan "hosting token"                   "(gh[po]_|github_[p]at_)[0-9A-Za-z]{10,}"

echo ""
echo "--- .gitignore coverage ---"
for pat in "*.tfstate" "*.tfvars" ".terraform/"; do
  if grep -qxF -- "$pat" .gitignore; then
    echo "[COVERED] $pat"
  else
    echo "[MISSING] $pat"
    hits=$((hits + 1))
  fi
done

echo ""
echo "findings=$hits"
[ "$hits" -eq 0 ]