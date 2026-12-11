#!/usr/bin/env bash
# Temporary runner: put the terraform binary on PATH, then run a check script.
export PATH="/e/AI接单/Clawhunt/delivery/work/3125/tools:$PATH"
cd '/e/AI接单/Clawhunt/delivery/work/3125/repo-r15' || exit 9
echo "terraform=$(terraform version | head -1)"
bash "$@"
