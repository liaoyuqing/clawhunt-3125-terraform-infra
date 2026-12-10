# module: redis

Status: interface only in this delivery (inputs and outputs are final; no
resources are created yet). Resource definitions arrive with the follow-up
ticket below, and the calling environments do not need to change.

Managed Redis for cache and short-lived session data.

## Planned resources

- `alicloud_kvstore_instance` - community edition, VPC-only endpoint
- `alicloud_kvstore_backup_policy` - daily backup
- Connection password supplied through an environment variable, never in git

## Inputs

| Name | Type | Required | Description |
| --- | --- | --- | --- |
| `name` | `string` | yes | Prefix for every resource name, non-empty |
| `tags` | `map(string)` | yes | Applied to every resource; must contain `env`, `owner_team`, `cost_center` |

## Outputs

| Name | Description |
| --- | --- |
| `name` | Echo of the resolved name prefix |
| `tags` | Echo of the resolved tag map |

## Contract

- Every resource carries `var.tags`; nothing is created without the three
  mandatory keys, which the variable validation enforces.
- Every resource name starts with `var.name`, so the environment prefix
  (`<project_prefix>-<env>-`) shows up in the console and in billing.
- Private by default: no public endpoints except the bastion, and no
  credential material in git.
