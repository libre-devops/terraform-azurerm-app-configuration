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
