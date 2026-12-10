# module: network

Status: interface only in this delivery (inputs and outputs are final; no
resources are created yet). Resource definitions arrive with the follow-up
ticket below, and the calling environments do not need to change.

VPC, vSwitches, NAT gateway and route tables for one environment.

## Planned resources

- `alicloud_vpc` - one VPC per environment, CIDR from the environment plan
- `alicloud_vswitch` - three switches: application, database, bastion
- `alicloud_nat_gateway` + `alicloud_eip_address` - outbound traffic for the private switches
- `alicloud_route_table` / `alicloud_route_entry` - default route through the NAT gateway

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
