# Remote state for this environment: the native "oss" backend of Terraform.
#
# "oss" ships inside the Terraform binary (>= 1.6, no extra provider plugin) and
# covers both halves of the requirement: the state object is written to the OSS
# bucket, and the state lock is a row in a Table Store (OTS) table, taken with a
# conditional write and released on exit.
#
# The block is deliberately empty. Every account-specific value (bucket, prefix,
# region, OSS endpoint, Table Store endpoint and table, credentials) is passed at
# init time with
#   terraform init -backend-config=<file>
# so no bucket name, endpoint, account id or key material is committed. The
# template is docs/backend-config.example.hcl; bootstrap/ prints a ready file.
terraform {
  backend "oss" {}
}
