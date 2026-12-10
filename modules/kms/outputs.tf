output "name" {
  description = "Name prefix handed to the kms module."
  value       = var.name
}

output "tags" {
  description = "Tag map handed to the kms module."
  value       = var.tags
}
