terraform {
  required_version = ">= 1.6.0, < 2.0.0"

  required_providers {
    alicloud = {
      source  = "aliyun/alicloud"
      version = "1.291.0"
    }
  }
}

# One-time bootstrap: creates the two resources that every environment needs
# before it can hold remote state.
#
#   1. object storage bucket: private ACL, versioning on, server-side encryption
#   2. table store instance + table: the state lock table
#
# Both carry prevent_destroy, so a stray destroy plan stops before deleting the
# state store. Run this once per environment from an account administrator, then
# copy the outputs into the backend.tf block of envs/<env>.

provider "alicloud" {
  region = var.region

  # Credentials come from ALICLOUD_ACCESS_KEY / ALICLOUD_SECRET_KEY or a RAM role.
}

resource "alicloud_oss_bucket" "tfstate" {
  bucket        = var.state_bucket
  force_destroy = false

  versioning {
    status = "Enabled"
  }

  server_side_encryption_rule {
    sse_algorithm = "AES256"
  }

  tags = merge(var.tags, {
    purpose = "terraform-state"
  })

  lifecycle {
    prevent_destroy = true
  }
}

# The bucket-level ACL lives in its own resource since provider 1.220.0.
resource "alicloud_oss_bucket_acl" "tfstate" {
  bucket = alicloud_oss_bucket.tfstate.bucket
  acl    = "private"

  lifecycle {
    prevent_destroy = true
  }
}

resource "alicloud_ots_instance" "lock" {
  name          = var.lock_instance
  description   = "Terraform state lock table for ${var.project_prefix}-${var.env}"
  accessed_by   = "Any"
  instance_type = "HighPerformance"

  tags = merge(var.tags, {
    purpose = "terraform-state-lock"
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "alicloud_ots_table" "lock" {
  instance_name = alicloud_ots_instance.lock.name
  table_name    = var.lock_table

  primary_key {
    name = "LockID"
    type = "String"
  }

  time_to_live = -1
  max_version  = 1

  lifecycle {
    prevent_destroy = true
  }
}