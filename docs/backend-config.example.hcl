# Template for the -backend-config file of envs/<env>.
#
# Copy to a path outside the repository (for example ../secrets/dev.backend.hcl),
# replace every REPLACE_ME, then run:
#
#   terraform -chdir=envs/dev init -backend-config=../secrets/dev.backend.hcl
#
# bootstrap/ prints exactly this file (output "backend_config_file"), so the values
# come from the bootstrap run rather than from hand editing backend.tf.
#
# Credentials are NOT in this file: the s3 backend reads the standard
# AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY (or AWS_PROFILE) environment
# variables, which is why no key material is ever written to disk.

bucket = "REPLACE_ME-state-bucket"
key    = "envs/dev/terraform.tfstate"
region = "REPLACE_ME-region"

# Object storage endpoint. Leave unset for AWS; set it for an S3-compatible
# endpoint. This provider-side endpoint must use virtual-hosted addressing.
endpoints = {
  s3 = "https://REPLACE_ME-endpoint"
}

# Path style must stay false: the object store rejects path-style requests.
# (Terraform < 1.9 spelled this force_path_style; the old name still works but warns.)
use_path_style = false

# Lock table (DynamoDB protocol). skip_* flags only exist for endpoints that do
# not implement the AWS metadata/credential endpoints.
dynamodb_table = "REPLACE_ME-lock-table"
skip_credentials_validation = true
skip_metadata_api_check     = true
skip_region_validation      = true
skip_requesting_account_id  = true