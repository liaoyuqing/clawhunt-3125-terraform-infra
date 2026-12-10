output "name_prefix" {
  description = "Prefix shared by every resource of this environment."
  value       = local.name_prefix
}

output "common_tags" {
  description = "Tags applied to every resource; the modules receive this map."
  value       = local.common_tags
}
