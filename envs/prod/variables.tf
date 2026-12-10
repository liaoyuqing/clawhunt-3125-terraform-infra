variable "region" {
  description = "Alibaba Cloud region for every resource of this environment."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+(-[a-z]+)*(-[0-9])?$", var.region))
    error_message = "region must be a full region id such as cn-shanghai, cn-hangzhou or ap-southeast-1."
  }
}

variable "project_prefix" {
  description = "Short lowercase prefix shared by resource and bucket names."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,19}$", var.project_prefix))
    error_message = "project_prefix must be 2-20 characters, start with a lowercase letter and use only lowercase letters, digits or hyphens."
  }
}

variable "env" {
  description = "Environment name; also the directory name under envs/."
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.env)
    error_message = "env must be one of dev, test or prod (got \"${var.env}\")."
  }
}

variable "state_bucket" {
  description = "Object storage bucket that holds the remote state file."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.state_bucket))
    error_message = "state_bucket must be 3-63 characters of lowercase letters, digits or hyphens, starting and ending with a letter or digit."
  }
}

variable "lock_table" {
  description = "Table Store table used for state locking."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_]{3,255}$", var.lock_table))
    error_message = "lock_table must be 3-255 characters of letters, digits or underscores."
  }
}

variable "tags" {
  description = "Resource tags applied to every object; env, owner_team and cost_center are mandatory."
  type        = map(string)

  validation {
    condition = alltrue([
      for key in ["env", "owner_team", "cost_center"] :
      contains(keys(var.tags), key) && length(trimspace(lookup(var.tags, key, ""))) > 0
    ])
    error_message = "tags must contain a non-empty value for env, owner_team and cost_center."
  }

  validation {
    condition     = !contains(keys(var.tags), "env") || var.tags["env"] == var.env
    error_message = "tags[\"env\"] must equal var.env, so one state file can never be tagged with another environment name."
  }
}