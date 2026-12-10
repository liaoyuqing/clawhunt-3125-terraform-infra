output "name" {
  description = "Name prefix handed to the postgres module."
  value       = var.name
}

output "tags" {
  description = "Tag map handed to the postgres module."
  value       = var.tags
}
