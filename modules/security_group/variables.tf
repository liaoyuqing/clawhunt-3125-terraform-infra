variable "name" {
  description = "Name prefix for every resource created by the security_group module."
  type        = string

  validation {
    condition     = length(trimspace(var.name)) > 0
    error_message = "name must not be empty."
  }
}

variable "tags" {
  description = "Tags applied to every resource; env, owner_team and cost_center are mandatory."
  type        = map(string)

  validation {
    condition = alltrue([
      for key in ["env", "owner_team", "cost_center"] :
      contains(keys(var.tags), key) && length(trimspace(lookup(var.tags, key, ""))) > 0
    ])
    error_message = "tags must contain a non-empty value for env, owner_team and cost_center."
  }
}
