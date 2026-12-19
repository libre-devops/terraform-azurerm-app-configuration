# Azure App Configuration stores keyed by name, with their data-plane keys and feature flags. The
# resource group is passed by id and parsed. Keys and features can target a store created in the same
# call (by its map key) or an EXISTING store (by configuration_store_id): the split matters because
# data-plane writes need the App Configuration Data Owner role on the store, and a fresh RBAC grant is
# eventually consistent, so a consumer typically creates the store in one module call, grants the
# role (role-assignment module plus a time_sleep), then writes keys and features in a second call
# against the store id. resource_group_id and location are only needed when stores are created here,
# so a data-only call can omit them.
locals {
  rg                  = var.resource_group_id != null ? provider::azurerm::parse_resource_id(var.resource_group_id) : null
  resource_group_name = var.resource_group_id != null ? local.rg.resource_group_name : null

  # System-assigned unless the caller says otherwise: identity = { type = "None" } opts out.
  identities = {
    for k, v in var.app_configurations : k => (
      v.identity == null ? { type = "SystemAssigned", identity_ids = tolist(null) } :
      v.identity.type == "None" ? null : v.identity
    )
  }
}

resource "azurerm_app_configuration" "this" {
  for_each = var.app_configurations

  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = var.tags

  name                       = each.key
  sku                        = each.value.sku
  local_auth_enabled         = each.value.local_auth_enabled
  public_network_access      = each.value.public_network_access
  purge_protection_enabled   = each.value.purge_protection_enabled
  soft_delete_retention_days = each.value.soft_delete_retention_days

  data_plane_proxy_authentication_mode             = each.value.data_plane_proxy_authentication_mode
  data_plane_proxy_private_link_delegation_enabled = each.value.data_plane_proxy_private_link_delegation_enabled

  dynamic "identity" {
    for_each = local.identities[each.key] == null ? [] : [local.identities[each.key]]
    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  dynamic "encryption" {
    for_each = each.value.encryption != null ? [each.value.encryption] : []
    content {
      key_vault_key_identifier = encryption.value.key_vault_key_identifier
      identity_client_id       = encryption.value.identity_client_id
    }
  }

  dynamic "replica" {
    for_each = each.value.replicas
    content {
      name     = replica.key
      location = replica.value.location
    }
  }
}

resource "azurerm_app_configuration_key" "this" {
  for_each = var.app_configuration_keys

  configuration_store_id = each.value.configuration_store_id != null ? each.value.configuration_store_id : azurerm_app_configuration.this[each.value.app_configuration_key].id

  key                 = coalesce(each.value.key, each.key)
  label               = each.value.label
  type                = each.value.type
  value               = each.value.value
  vault_key_reference = each.value.vault_key_reference
  content_type        = each.value.content_type
  locked              = each.value.locked
  tags                = each.value.tags
}

resource "azurerm_app_configuration_feature" "this" {
  for_each = var.app_configuration_features

  configuration_store_id = each.value.configuration_store_id != null ? each.value.configuration_store_id : azurerm_app_configuration.this[each.value.app_configuration_key].id

  name        = coalesce(each.value.name, each.key)
  description = each.value.description
  enabled     = each.value.enabled
  key         = each.value.key
  label       = each.value.label
  locked      = each.value.locked
  tags        = each.value.tags

  percentage_filter_value = each.value.percentage_filter_value

  dynamic "targeting_filter" {
    for_each = each.value.targeting_filters
    content {
      default_rollout_percentage = targeting_filter.value.default_rollout_percentage
      users                      = targeting_filter.value.users

      dynamic "groups" {
        for_each = targeting_filter.value.groups
        content {
          name               = groups.value.name
          rollout_percentage = groups.value.rollout_percentage
        }
      }
    }
  }

  dynamic "timewindow_filter" {
    for_each = each.value.timewindow_filters
    content {
      start = timewindow_filter.value.start
      end   = timewindow_filter.value.end
    }
  }

  dynamic "custom_filter" {
    for_each = each.value.custom_filters
    content {
      name       = custom_filter.value.name
      parameters = custom_filter.value.parameters
    }
  }
}
