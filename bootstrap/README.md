# bootstrap

One-time stack that creates the remote state store for one environment:

| Resource | Setting | Why |
| --- | --- | --- |
| `alicloud_oss_bucket.tfstate` | versioning `Enabled`, SSE `AES256`, `prevent_destroy` | every write keeps the previous object version, bytes are encrypted at rest, and a destroy plan cannot remove it |
| `alicloud_oss_bucket_acl.tfstate` | `acl = "private"`, `prevent_destroy` | the state bucket is never public |
| `alicloud_ots_instance.lock` | `HighPerformance`, `prevent_destroy` | hosts the lock table, survives a destroy plan |
| `alicloud_ots_table.lock` | primary key `LockID` (STRING), `time_to_live = -1`, `max_version = 1`, `prevent_destroy` | one row per held lock; a lock row never expires or keeps history |

## Run order

```bash
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan -out=bootstrap.out
terraform apply bootstrap.out
terraform output -raw backend_config_file > ../secrets/dev.backend.hcl
```

The last line writes the `-backend-config` file for `envs/dev` **outside** the
repository (`../secrets/` is git-ignored). `envs/<env>/backend.tf` stays an empty
`backend "oss" {}` block, so no bucket name or endpoint is ever committed. Then:

```bash
make init ENV=dev BACKEND_CONFIG=../secrets/dev.backend.hcl
```

Buckets are globally unique: append an account-specific suffix to
`state_bucket` if the name is already taken. The same applies to
`lock_instance`, which is account-unique inside one region.

## Note on the lock table

The `oss` backend locks through Table Store itself: `PutRow` with
`Condition.row_existence = EXPECT_NOT_EXIST` on a row whose id is the state path, and
`DeleteRow` when the command exits. The table above is exactly what it writes to -
primary key `LockID` (STRING), no TTL, one version - so `tablestore_endpoint` plus
`tablestore_table` in the backend configuration is all the wiring the lock needs.
