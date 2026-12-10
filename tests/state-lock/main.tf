# Minimal stack used to reproduce a state lock conflict in two terminals.
#
# The backend block is empty: the endpoint, bucket and lock table come from a
# backend configuration file written by run-lock-conflict.mjs at run time, so
# no account name or credential is committed.
terraform {
  required_version = ">= 1.6.0, < 2.0.0"

  backend "s3" {}
}

resource "terraform_data" "demo" {
  input = "state-lock-demo"
}
