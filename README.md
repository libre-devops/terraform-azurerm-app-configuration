<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure App Configuration

Creates Azure App Configuration stores with their geo-replicas, configuration keys, and feature flags.

[![CI](https://github.com/libre-devops/terraform-azurerm-app-configuration/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-app-configuration/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-app-configuration?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-app-configuration/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-app-configuration)](./LICENSE)

---

## Overview

App Configuration stores keyed by name, covering the full `azurerm_app_configuration` surface (sku,
identity, customer-managed-key encryption, geo-replicas, soft delete and purge protection, ARM data
plane proxy) plus the data plane: **configuration keys** (`azurerm_app_configuration_key`) and
**feature flags** (`azurerm_app_configuration_feature`, with targeting, timewindow, custom, and
percentage filters). Secure by default: **access keys disabled** (`local_auth_enabled = false`, the
data plane is Entra ID only, which is also how this module writes keys and features), and a
**system-assigned managed identity** unless `identity` is set (`identity = { type = "None" }` for
none, or user-assigned identities with `identity_ids`). The store has no IP firewall, so
`public_network_access` defaults to Enabled; set it to Disabled and reach the store through the
`private-endpoint` module for network isolation. The resource group is passed by id.

Keys and features target a store created in the same call (by its map key) or an **existing** store
(by `configuration_store_id`). The split matters because writing the data plane needs the
**App Configuration Data Owner** role on the store, and a fresh grant is eventually consistent: a
consumer typically creates the store in one call, grants the role (`role-assignment` module plus a
`time_sleep`), then writes keys and features in a second, data-only call against the store id (which
needs no `resource_group_id` or `location`).

> A `kv` value lands in the store **and in Terraform state** in plain text (the provider has no
> write-only variant for App Configuration keys). Put secrets in Key Vault and reference them with
> `type = "vault"` and `vault_key_reference`; a check block warns when a kv key name looks like a
> credential.

## Usage

```hcl
module "app_configuration" {
  source  = "libre-devops/app-configuration/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  app_configurations = {
    "appcs-ldo-uks-prd-001" = {
      replicas = {
        "ukwest" = { location = "ukwest" }
      }
    }
  }

  app_configuration_keys = {
    "app/greeting" = {
      app_configuration_key = "appcs-ldo-uks-prd-001"
      value                 = "hello"
    }
  }
}
```

The inline `app_configuration_keys` form above only works when the applier already holds a data-plane
role on new stores' scope (for example an inherited subscription-level grant); otherwise use the
two-call pattern shown in [`examples/complete`](./examples/complete).

## Upgrading from 5.0.x to 5.1.0

**System-assigned identity.** Every store now gets a system-assigned managed identity unless
`identity` is set. An existing store that had no identity gets an in-place update that adds one on
the next apply; nothing is replaced. To keep a store without one, set `identity = { type = "None" }`
on it:

```hcl
app_configurations = {
  "appcs-ldo-uks-prd-001" = {
    identity = { type = "None" }
  }
}
```

A store that already sets `identity` plans as it did on 5.0.x. 5.1.0 also checks at plan time what
the provider or Azure refused at apply: `identity.type` must be `None`, `SystemAssigned`,
`UserAssigned` or `"SystemAssigned, UserAssigned"`, and `identity_ids` is required for a
`UserAssigned` type and not allowed for the others. Customer-managed-key `encryption` still needs an
identity, so it cannot be combined with `identity = { type = "None" }`.

## Examples

- [`examples/minimal`](./examples/minimal) - a single store with the secure defaults.
- [`examples/complete`](./examples/complete) - a store with a geo-replica and the default
  system-assigned identity, the App Configuration Data Owner grant with an RBAC settle, and a data-only second call
  writing keys (plain, JSON, locked, and optionally vault-referenced) and feature flags exercising
  every filter type.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `access_keys_off` | `azurerm_app_configuration` | Set `local_auth_enabled` to false, so that the store's access keys stop working and only Microsoft Entra ID gives access to the data. |
| `secrets_in_key_vault` | `azurerm_app_configuration_key` | Set type to vault and point `vault_key_reference` at a Key Vault secret, so that not everybody who can read the store or the Terraform state can read the secret. Ignore this if the value is not a secret. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just plan`, `just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform
policies and their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror
the action, including the storage firewall dance; `just e2e` applies an example then always
destroys it, defaulting to `minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_app_configuration.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/app_configuration) | resource |
| [azurerm_app_configuration_feature.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/app_configuration_feature) | resource |
| [azurerm_app_configuration_key.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/app_configuration_key) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_app_configuration_features"></a> [app\_configuration\_features](#input\_app\_configuration\_features) | Feature flags to write, keyed by a friendly name (the flag name defaults to the map key).<br/>Each entry targets exactly one store: app\_configuration\_key references a store created in this<br/>call by its map key, configuration\_store\_id an existing store by id. Filters (targeting,<br/>timewindow, custom, percentage) gate when the flag evaluates true. Writing features needs the<br/>App Configuration Data Owner role on the store; a fresh grant is eventually consistent, so<br/>settle it (time\_sleep) before the first write. | <pre>map(object({<br/>    app_configuration_key  = optional(string)<br/>    configuration_store_id = optional(string)<br/><br/>    name                    = optional(string)<br/>    description             = optional(string)<br/>    enabled                 = optional(bool, false)<br/>    key                     = optional(string)<br/>    label                   = optional(string)<br/>    locked                  = optional(bool, false)<br/>    percentage_filter_value = optional(number)<br/>    targeting_filters = optional(list(object({<br/>      default_rollout_percentage = number<br/>      users                      = optional(list(string), [])<br/>      groups = optional(list(object({<br/>        name               = string<br/>        rollout_percentage = number<br/>      })), [])<br/>    })), [])<br/>    timewindow_filters = optional(list(object({<br/>      start = optional(string)<br/>      end   = optional(string)<br/>    })), [])<br/>    custom_filters = optional(list(object({<br/>      name       = string<br/>      parameters = optional(map(string), {})<br/>    })), [])<br/>    tags = optional(map(string), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_app_configuration_keys"></a> [app\_configuration\_keys](#input\_app\_configuration\_keys) | Configuration keys to write, keyed by a friendly name (the configuration key defaults to the map<br/>key). Each entry targets exactly one store: app\_configuration\_key references a store created in<br/>this call by its map key, configuration\_store\_id an existing store by id. type kv stores value<br/>directly (it lands in the store AND in Terraform state, so put secrets in Key Vault and use type<br/>vault with vault\_key\_reference instead). Writing keys needs the App Configuration Data Owner role<br/>on the store; a fresh grant is eventually consistent, so settle it (time\_sleep) before the first<br/>write. | <pre>map(object({<br/>    app_configuration_key  = optional(string)<br/>    configuration_store_id = optional(string)<br/><br/>    key                 = optional(string)<br/>    label               = optional(string)<br/>    type                = optional(string, "kv")<br/>    value               = optional(string)<br/>    vault_key_reference = optional(string)<br/>    content_type        = optional(string)<br/>    locked              = optional(bool, false)<br/>    tags                = optional(map(string), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_app_configurations"></a> [app\_configurations](#input\_app\_configurations) | App Configuration stores to create, keyed by store name. Full azurerm\_app\_configuration surface:<br/>sku (free, developer, standard, premium), identity, customer-managed-key encryption, replicas<br/>(geo-replication, keyed by replica name), soft delete and purge protection, and the ARM data<br/>plane proxy settings.<br/><br/>Secure defaults: local\_auth\_enabled false (access keys disabled, data plane is Entra ID only,<br/>which is also how this module writes keys and features). public\_network\_access defaults to<br/>Enabled because the store has no IP firewall: to lock it down set it to Disabled and reach the<br/>store through a private endpoint (private-endpoint module). Purge protection follows the<br/>provider default (off); soft delete (7 days) still protects deleted stores, and disposable<br/>stores stay reusable by name.<br/><br/>Identity: each store gets a system-assigned identity unless identity is set.<br/>identity = { type = "None" } leaves a store with no identity (not with encryption);<br/>UserAssigned or "SystemAssigned, UserAssigned" take identity\_ids. | <pre>map(object({<br/>    sku                        = optional(string, "standard")<br/>    local_auth_enabled         = optional(bool, false)<br/>    public_network_access      = optional(string, "Enabled")<br/>    purge_protection_enabled   = optional(bool, false)<br/>    soft_delete_retention_days = optional(number, 7)<br/><br/>    data_plane_proxy_authentication_mode             = optional(string)<br/>    data_plane_proxy_private_link_delegation_enabled = optional(bool)<br/><br/>    # Identity. Unset means SystemAssigned; type "None" means no identity.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/><br/>    encryption = optional(object({<br/>      key_vault_key_identifier = optional(string)<br/>      identity_client_id       = optional(string)<br/>    }))<br/><br/>    replicas = optional(map(object({<br/>      location = string<br/>    })), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the stores. Only needed when app\_configurations is non-empty; a data-only call (keys and features against existing stores) can omit it. | `string` | `null` | no |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource id of the resource group to create the stores in. The name and subscription are parsed from it (pass the rg module's ids output). Only needed when app\_configurations is non-empty; a data-only call (keys and features against existing stores) can omit it. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to the stores. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_app_configuration_ids_zipmap"></a> [app\_configuration\_ids\_zipmap](#output\_app\_configuration\_ids\_zipmap) | Map of store name to an object of its name and resource id, for easy composition. |
| <a name="output_app_configurations"></a> [app\_configurations](#output\_app\_configurations) | Map of store name to its useful (non-sensitive) attributes. |
| <a name="output_endpoints"></a> [endpoints](#output\_endpoints) | Map of store name to its data-plane endpoint URL. |
| <a name="output_feature_ids"></a> [feature\_ids](#output\_feature\_ids) | Map of feature entry key to its resource id. |
| <a name="output_identities"></a> [identities](#output\_identities) | Map of store name to its managed identity (type, identity\_ids, principal\_id, tenant\_id): the system-assigned identity every store has by default, null where identity is None. |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of store name to resource id. |
| <a name="output_key_ids"></a> [key\_ids](#output\_key\_ids) | Map of key entry key to its resource id. |
| <a name="output_primary_read_keys"></a> [primary\_read\_keys](#output\_primary\_read\_keys) | Map of store name to its primary read access key (id, secret, connection\_string). Empty objects when local auth is disabled. |
| <a name="output_primary_write_keys"></a> [primary\_write\_keys](#output\_primary\_write\_keys) | Map of store name to its primary write access key (id, secret, connection\_string). Empty objects when local auth is disabled. |
| <a name="output_replica_endpoints"></a> [replica\_endpoints](#output\_replica\_endpoints) | Map of store name to a map of replica name to replica endpoint URL. |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | Resource group name parsed from resource\_group\_id, null on a data-only call. |
| <a name="output_secondary_read_keys"></a> [secondary\_read\_keys](#output\_secondary\_read\_keys) | Map of store name to its secondary read access key (id, secret, connection\_string). Empty objects when local auth is disabled. |
| <a name="output_secondary_write_keys"></a> [secondary\_write\_keys](#output\_secondary\_write\_keys) | Map of store name to its secondary write access key (id, secret, connection\_string). Empty objects when local auth is disabled. |
| <a name="output_subscription_id"></a> [subscription\_id](#output\_subscription\_id) | Subscription id parsed from resource\_group\_id, null on a data-only call. |
<!-- END_TF_DOCS -->
