# Minimal stack used to reproduce a state lock conflict in two terminals.
#
# The backend block is empty: bucket, endpoints and lock table come from a
# backend configuration file built by tests/state-lock/mock-env.sh at run time,
# so no account name, address or credential is committed.
terraform {
  required_version = ">= 1.6.0, < 2.0.0"

  backend "oss" {}
}

resource "terraform_data" "demo" {
  input = "state-lock-demo"
}
