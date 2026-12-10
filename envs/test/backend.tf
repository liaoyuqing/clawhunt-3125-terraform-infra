# Remote state for this environment: Terraform's built-in "s3" backend.
#
# The block is deliberately empty. Every account-specific value (bucket, key,
# region, endpoint, lock table) is passed at init time with
#   terraform init -backend-config=<file>
# so no bucket name, endpoint or account id lives in the repository.
#
# Why the s3 backend: the object store exposes an S3-compatible API, and this
# exact backend code path can be exercised end to end against a local
# S3-compatible mock (tests/state-lock/), so init, validate and the lock
# conflict are all proven on one configuration. See README section 6.
terraform {
  backend "s3" {}
}
