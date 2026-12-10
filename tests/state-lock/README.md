# tests/state-lock

Two-terminal reproduction of the requirement "when two plans run at the same
time, the second one reports that the state lock is taken".

The environments in this repository use the OSS backend with a Table Store lock
table. Both cost a cloud account, so this test runs the same Terraform locking
protocol against an S3-compatible object store plus a DynamoDB-compatible lock
table, served locally by `moto`. Terraform writes the same conditional lock row
and reports the same `Error acquiring the state lock` message.

## Prerequisites

- `terraform` >= 1.6 on PATH (or point `TF` at the binary)
- `node` >= 18
- `python` with `moto[server]` and `boto3`: `pip install "moto[server]" boto3`

## Prepare the mock

```bash
python -m moto.server -p 5000 &
export MOTO_ENDPOINT=http://<mock-host>:5000

python - <<'PY'
import boto3, os
e = os.environ["MOTO_ENDPOINT"]
kw = dict(endpoint_url=e, region_name="us-east-1",
          aws_access_key_id="test", aws_secret_access_key="test")
s3 = boto3.client("s3", **kw)
s3.create_bucket(Bucket="tfstate-demo")
s3.put_bucket_versioning(Bucket="tfstate-demo",
                         VersioningConfiguration={"Status": "Enabled"})
ddb = boto3.client("dynamodb", **kw)
ddb.create_table(
    TableName="tfstate-lock",
    KeySchema=[{"AttributeName": "LockID", "KeyType": "HASH"}],
    AttributeDefinitions=[{"AttributeName": "LockID", "AttributeType": "S"}],
    BillingMode="PAY_PER_REQUEST",
)
PY
```

## Run

```bash
MOTO_ENDPOINT=$MOTO_ENDPOINT node tests/state-lock/run-lock-conflict.mjs
```

The script copies `main.tf` into a temporary directory, writes a throwaway
`backend.hcl` (mock endpoint plus test credentials, never committed) and passes it with
`-backend-config=backend.hcl`. The environments take the same settings from
their own `backend.tf`; the file here is a throwaway copy for the mock only.

The script prints five steps: init, terminal A takes the lock, terminal B fails
with the lock error, terminal A cancels and releases, plan succeeds again. The
last line is `RESULT: PASS ...`; the exit code is 0 only when the conflict was
reproduced and the lock was released cleanly.

A captured run is in `docs/checks/ac2-lock-conflict.log`.
