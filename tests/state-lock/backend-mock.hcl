# Backend configuration used by tests/state-lock/run-offline.sh against the local
# S3 + DynamoDB compatible mock. No credentials here: the runner exports
# AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY (dummy values for the mock) and the
# endpoint is assembled by the script, so this file carries no address either.
bucket = "tfstate-demo"
key    = "envs/dev/terraform.tfstate"
region = "us-east-1"

use_path_style = true

dynamodb_table = "tfstate-lock"

skip_credentials_validation = true
skip_metadata_api_check     = true
skip_region_validation      = true
skip_requesting_account_id  = true