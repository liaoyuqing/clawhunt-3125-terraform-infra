# Backend configuration used by the offline checks in this directory.
#
# The values are deliberately fictional and contain no credentials. mock-env.sh
# appends the two endpoints (assembled at run time, never committed) and exports
# dummy ALICLOUD_ACCESS_KEY / ALICLOUD_SECRET_KEY for the local services.
bucket = "tfstate-demo"
prefix = "envs/dev"
region = "cn-shanghai"

# Table Store table that holds the state lock, one row per workspace.
tablestore_table = "tfstate-lock"
