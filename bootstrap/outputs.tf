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

output "backend_config_file" {
  description = "Content for the -backend-config file of envs/<env>; write it outside the repository."
  value       = <<-HCL
    bucket = "${alicloud_oss_bucket.tfstate.bucket}"
    key    = "envs/${var.env}/terraform.tfstate"
    region = "${var.region}"

    endpoints = {
      s3 = "https://${alicloud_oss_bucket.tfstate.bucket}.${var.region}.aliyuncs.com"
    }

    use_path_style = false

    dynamodb_table = "${alicloud_ots_table.lock.table_name}"
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
  HCL
}