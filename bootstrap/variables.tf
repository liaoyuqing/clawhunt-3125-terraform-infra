variable "region" {
  description = "Region that hosts the state bucket and the lock table."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+(-[a-z]+)*(-[0-9])?$", var.region))
    error_message = "region must be a full region id such as cn-shanghai or cn-hangzhou."
  }
}

variable "project_prefix" {
  description = "Short lowercase prefix shared by the bucket and the lock instance."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,19}$", var.project_prefix))
    error_message = "project_prefix must be 2-20 characters, start with a lowercase letter and use only lowercase letters, digits or hyphens."
  }
}

variable "env" {
  description = "Environment this state store belongs to."
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.env)
    error_message = "env must be one of dev, test or prod (got \"${var.env}\")."
  }
}

variable "state_bucket" {
  description = "Object storage bucket that will hold the state files of this environment."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.state_bucket))
    error_message = "state_bucket must be 3-63 characters of lowercase letters, digits or hyphens, starting and ending with a letter or digit."
  }
}

variable "lock_instance" {
  description = "Table Store instance that hosts the lock table."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,15}$", var.lock_instance))
    error_message = "lock_instance must be 3-16 characters, start with a lowercase letter and use only lowercase letters, digits or hyphens."
  }
}

variable "lock_table" {
  description = "Table Store table used for state locking (one row per held lock)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_]{3,255}$", var.lock_table))
    error_message = "lock_table must be 3-255 characters of letters, digits or underscores."
  }
}

variable "tags" {
  description = "Tags applied to the state bucket and the lock instance."
  type        = map(string)

  validation {
    condition = alltrue([
      for key in ["env", "owner_team", "cost_center"] :
      contains(keys(var.tags), key) && length(trimspace(lookup(var.tags, key, ""))) > 0
    ])
    error_message = "tags must contain a non-empty value for env, owner_team and cost_center."
  }
}