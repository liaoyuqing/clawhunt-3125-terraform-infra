# bootstrap

One-time stack that creates the remote state store for one environment:

| Resource | Setting | Why |
| --- | --- | --- |
| `alicloud_oss_bucket.tfstate` | `acl = "private"`, versioning `Enabled`, SSE `AES256`, `prevent_destroy` | state is private, every write keeps the previous object version, bytes are encrypted at rest, and a destroy plan cannot remove it |
| `alicloud_ots_instance.lock` | `HighPerformance`, `prevent_destroy` | hosts the lock table, survives a destroy plan |
| `alicloud_ots_table.lock` | primary key `LockID` (STRING), `time_to_live = -1`, `max_version = 1`, `prevent_destroy` | one row per held lock; a lock row never expires or keeps history |

## Run order

```bash
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan -out=bootstrap.out
terraform apply bootstrap.out
terraform output -json backend_arguments
```

Copy the printed values into the `backend "oss" {}` block of
`envs/<env>/backend.tf`, then initialise that environment with
`make init ENV=<env>`.

Buckets are globally unique: append an account-specific suffix to
`state_bucket` if the name is already taken. The same applies to
`lock_instance`, which is account-unique inside one region.
