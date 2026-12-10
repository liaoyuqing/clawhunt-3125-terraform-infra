# Remote state for this environment.
#
# The backend block stays empty on purpose: bucket, key, region and the
# Table Store lock table come from envs/test/backend.hcl at init time, so no
# account-specific name or credential is committed. See README "Remote state".
#
#   terraform init -backend-config=backend.hcl
#   make init ENV=test        (same thing)
terraform {
  backend "oss" {}
}
