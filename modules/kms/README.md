# module: kms

Status: interface only in this delivery (inputs and outputs are final; no
resources are created yet). Resource definitions arrive with the follow-up
ticket below, and the calling environments do not need to change.

Customer managed keys that encrypt state, disks and application buckets.

## Planned resources

- `alicloud_kms_key` - one CMK per environment, automatic rotation on
- `alicloud_kms_alias` - stable alias `<prefix>-<env>-cmk`
- Key policy restricted to the deployment RAM role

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
