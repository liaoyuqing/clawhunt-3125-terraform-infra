terraform {
  required_version = ">= 1.6.0, < 2.0.0"

  required_providers {
    alicloud = {
      source  = "aliyun/alicloud"
      version = "1.291.0"
    }
  }
}

locals {
  name_prefix = "${var.project_prefix}-${var.env}"

  common_tags = merge(var.tags, {
    environment = var.env
    managed_by  = "terraform"
    project     = var.project_prefix
  })
}

provider "alicloud" {
  region = var.region

  # Credentials are read from ALICLOUD_ACCESS_KEY / ALICLOUD_SECRET_KEY or from a
  # RAM role attached to the runner. Nothing is set here on purpose.
}

# The eight platform modules are wired with the shared naming and tag contract.
# In this delivery each module is an interface shell (variables, outputs, README);
# resources land in the follow-up tickets listed in modules/<name>/README.md.

module "network" {
  source = "../../modules/network"
  name   = "${local.name_prefix}-network"
  tags   = local.common_tags
}

module "security_group" {
  source = "../../modules/security_group"
  name   = "${local.name_prefix}-security-group"
  tags   = local.common_tags
}

module "postgres" {
  source = "../../modules/postgres"
  name   = "${local.name_prefix}-postgres"
  tags   = local.common_tags
}

module "redis" {
  source = "../../modules/redis"
  name   = "${local.name_prefix}-redis"
  tags   = local.common_tags
}

module "oss" {
  source = "../../modules/oss"
  name   = "${local.name_prefix}-oss"
  tags   = local.common_tags
}

module "kms" {
  source = "../../modules/kms"
  name   = "${local.name_prefix}-kms"
  tags   = local.common_tags
}

module "bastion" {
  source = "../../modules/bastion"
  name   = "${local.name_prefix}-bastion"
  tags   = local.common_tags
}

module "compute" {
  source = "../../modules/compute"
  name   = "${local.name_prefix}-compute"
  tags   = local.common_tags
}

output "name_prefix" {
  description = "Prefix shared by every resource of this environment."
  value       = local.name_prefix
}

output "common_tags" {
  description = "Tags applied to every resource; the modules receive this map."
  value       = local.common_tags
}
