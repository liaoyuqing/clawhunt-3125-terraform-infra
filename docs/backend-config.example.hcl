# Template for the -backend-config file of envs/<env>.
#
# Copy it to a path outside the repository (for example ../secrets/dev.backend.hcl),
# replace every REPLACE_ME, then run:
#
#   terraform -chdir=envs/dev init -backend-config=../secrets/dev.backend.hcl
#
# bootstrap/ prints exactly this shape (output "backend_config_file"), so the values
# come from the bootstrap run instead of hand editing backend.tf.
#
# Credentials are NOT in this file. The oss backend reads ALICLOUD_ACCESS_KEY /
# ALICLOUD_SECRET_KEY from the environment, or picks up the RAM role attached to
# the ECS instance or CI runner, which is why no key material is written to disk.

bucket = "REPLACE_ME-state-bucket"
prefix = "envs/dev"
region = "REPLACE_ME-region"

# OSS endpoint of the state bucket (object storage side).
endpoint = "https://oss-REPLACE_ME-region.aliyuncs.com"

# Table Store (OTS) instance that holds the lock table, and the table itself.
# State locking is a conditional PutRow on this table; no DynamoDB involved.
tablestore_endpoint = "https://REPLACE_ME-ots-instance.REPLACE_ME-region.ots.aliyuncs.com"
tablestore_table    = "REPLACE_ME-lock-table"
