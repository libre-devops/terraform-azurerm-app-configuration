<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Exercises the fuller surface of this module. The environment comes from the Terraform workspace
(`terraform.workspace`), not a variable. Run it with `just e2e complete`, which applies the stack
then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
# Complete call: the full store surface plus the data plane. rg -> a store with a geo-replica and a
# system-assigned identity -> App Configuration Data Owner for the applier (data-plane RBAC is
# eventually consistent, so a time_sleep settles the grant) -> a second, data-only call of the same
# module writing keys and feature flags against the store id. The split exists BECAUSE of that RBAC
# settle: keys cannot be written in the same call that creates the store unless the applier already
# holds a data-plane role. Customer-managed-key encryption is supported by the module but not
# demonstrated live (it needs a Key Vault, a key, and a user-assigned identity; the mocked tests cover
# it). A vault-referenced key is likewise gated behind var.vault_secret_id. Blocks are ordered by
# dependency, top to bottom.
locals {
  location   = lookup(var.regions, var.loc, "uksouth")
  rg_name    = "rg-${var.short}-${var.loc}-${terraform.workspace}-appcs-cmp"
  appcs_name = "appcs-${var.short}-${var.loc}-${terraform.workspace}-cmp"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  environment     = "prd"
  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azurerm-app-configuration" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 4.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

data "azurerm_client_config" "current" {}

# The store: standard sku (replicas and soft delete need standard or premium), a geo-replica in a
# second region, a system-assigned identity, and access keys disabled (the secure default; everything
# below talks to the data plane with Entra ID). Disposable example store: purge protection off and
# the shortest soft-delete retention, so repeat runs can reuse the name.
module "app_configuration" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  app_configurations = {
    (local.appcs_name) = {
      sku                        = "standard"
      soft_delete_retention_days = 1

      identity = {
        type = "SystemAssigned"
      }

      replicas = {
        "ukwest" = { location = "ukwest" }
      }
    }
  }
}

# Grant the applier data-plane write access to the store via the role-assignment module.
module "appcs_rbac" {
  source  = "libre-devops/role-assignment/azurerm"
  version = "~> 4.0"

  role_assignments = {
    appcs-data-owner = {
      scope                            = module.app_configuration.ids[local.appcs_name]
      principal_ids                    = [data.azurerm_client_config.current.object_id]
      role_names                       = ["App Configuration Data Owner"]
      skip_service_principal_aad_check = true
    }
  }
}

# App Configuration data-plane RBAC is eventually consistent; wait before writing keys so the first
# apply does not race a 403 while the assignment propagates.
resource "time_sleep" "appcs_rbac_propagation" {
  create_duration = "120s"
  depends_on      = [module.appcs_rbac]
}

# Data-only call of the same module: keys and feature flags against the existing store, by id. A
# vault-referenced key is added only when var.vault_secret_id is supplied (it needs a Key Vault
# secret to point at); everything else applies as-is.
module "app_configuration_data" {
  source = "../../"

  app_configuration_keys = merge(
    {
      "app/greeting" = {
        configuration_store_id = module.app_configuration.ids[local.appcs_name]
        value                  = "hello"
        label                  = terraform.workspace
        tags                   = { Source = "terraform" }
      }
      "app/retry-policy" = {
        configuration_store_id = module.app_configuration.ids[local.appcs_name]
        value                  = jsonencode({ maxRetries = 3, backoffSeconds = 5 })
        content_type           = "application/json"
      }
      "app/locked-flag" = {
        configuration_store_id = module.app_configuration.ids[local.appcs_name]
        value                  = "do-not-edit"
        locked                 = true
      }
    },
    var.vault_secret_id == null ? {} : {
      "app/vault-backed" = {
        configuration_store_id = module.app_configuration.ids[local.appcs_name]
        type                   = "vault"
        vault_key_reference    = var.vault_secret_id
      }
    },
  )

  app_configuration_features = {
    "beta-banner" = {
      configuration_store_id = module.app_configuration.ids[local.appcs_name]
      description            = "Simple on/off flag."
      enabled                = true
    }
    "gradual-rollout" = {
      configuration_store_id = module.app_configuration.ids[local.appcs_name]
      enabled                = true
      targeting_filters = [{
        default_rollout_percentage = 50
        users                      = ["user@example.com"]
        groups                     = [{ name = "insiders", rollout_percentage = 100 }]
      }]
    }
    "winter-sale" = {
      configuration_store_id = module.app_configuration.ids[local.appcs_name]
      enabled                = true
      timewindow_filters = [{
        start = "Mon, 01 Dec 2025 00:00:00 GMT"
        end   = "Wed, 31 Dec 2025 23:59:59 GMT"
      }]
    }
    "percent-and-custom" = {
      configuration_store_id  = module.app_configuration.ids[local.appcs_name]
      enabled                 = true
      percentage_filter_value = 25
      custom_filters = [{
        name       = "Browser"
        parameters = { AllowedBrowsers = "Chrome, Edge" }
      }]
    }
  }

  depends_on = [time_sleep.appcs_rbac_propagation]
}
```

## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 4.0.0, < 5.0.0 |
| <a name="requirement_time"></a> [time](#requirement\_time) | >= 0.9.0, < 1.0.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 4.0.0, < 5.0.0 |
| <a name="provider_time"></a> [time](#provider\_time) | >= 0.9.0, < 1.0.0 |

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_app_configuration"></a> [app\_configuration](#module\_app\_configuration) | ../../ | n/a |
| <a name="module_app_configuration_data"></a> [app\_configuration\_data](#module\_app\_configuration\_data) | ../../ | n/a |
| <a name="module_appcs_rbac"></a> [appcs\_rbac](#module\_appcs\_rbac) | libre-devops/role-assignment/azurerm | ~> 4.0 |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 4.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

| Name | Type |
|------|------|
| [time_sleep.appcs_rbac_propagation](https://registry.terraform.io/providers/hashicorp/time/latest/docs/resources/sleep) | resource |
| [azurerm_client_config.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/client_config) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |
| <a name="input_vault_secret_id"></a> [vault\_secret\_id](#input\_vault\_secret\_id) | Optional Key Vault secret identifier (the versionless https URL) to demonstrate a vault-referenced key. Null by default so the example applies without a Key Vault; the mocked tests cover the vault type. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_app_configuration_ids_zipmap"></a> [app\_configuration\_ids\_zipmap](#output\_app\_configuration\_ids\_zipmap) | Map of store name to its name and resource id. |
| <a name="output_endpoints"></a> [endpoints](#output\_endpoints) | The data-plane endpoints of the App Configuration stores. |
| <a name="output_feature_ids"></a> [feature\_ids](#output\_feature\_ids) | The ids of the feature flags written to the store. |
| <a name="output_identities"></a> [identities](#output\_identities) | The managed identities of the stores. |
| <a name="output_key_ids"></a> [key\_ids](#output\_key\_ids) | The ids of the configuration keys written to the store. |
| <a name="output_replica_endpoints"></a> [replica\_endpoints](#output\_replica\_endpoints) | The endpoints of the geo-replicas, per store. |
| <a name="output_tags"></a> [tags](#output\_tags) | The tags applied to the resources. |
<!-- END_TF_DOCS -->
