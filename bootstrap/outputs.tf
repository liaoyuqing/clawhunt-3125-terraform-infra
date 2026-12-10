output "state_bucket" {
  description = "Bucket that holds the state files."
  value       = alicloud_oss_bucket.tfstate.bucket
}

output "lock_instance" {
  description = "Table Store instance that hosts the lock table."
  value       = alicloud_ots_instance.lock.name
}

output "lock_table" {
  description = "Table Store table used for state locking."
  value       = alicloud_ots_table.lock.table_name
}

output "backend_arguments" {
  description = "Values for the backend.tf block of envs/<env>."
  value = {
    bucket              = alicloud_oss_bucket.tfstate.bucket
    region              = var.region
    tablestore_endpoint = "https://${alicloud_ots_instance.lock.name}.${var.region}.ots.aliyuncs.com"
    tablestore_table    = alicloud_ots_table.lock.table_name
  }
}
