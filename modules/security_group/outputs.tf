output "name" {
  description = "Name prefix handed to the security_group module."
  value       = var.name
}

output "tags" {
  description = "Tag map handed to the security_group module."
  value       = var.tags
}
