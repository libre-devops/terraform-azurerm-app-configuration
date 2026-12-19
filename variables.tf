variable "app_configuration_features" {
  description = <<-EOT
    Feature flags to write, keyed by a friendly name (the flag name defaults to the map key).
    Each entry targets exactly one store: app_configuration_key references a store created in this
    call by its map key, configuration_store_id an existing store by id. Filters (targeting,
    timewindow, custom, percentage) gate when the flag evaluates true. Writing features needs the
    App Configuration Data Owner role on the store; a fresh grant is eventually consistent, so
    settle it (time_sleep) before the first write.
  EOT
  type = map(object({
    app_configuration_key  = optional(string)
    configuration_store_id = optional(string)

    name                    = optional(string)
    description             = optional(string)
    enabled                 = optional(bool, false)
    key                     = optional(string)
    label                   = optional(string)
    locked                  = optional(bool, false)
    percentage_filter_value = optional(number)
    targeting_filters = optional(list(object({
      default_rollout_percentage = number
      users                      = optional(list(string), [])
      groups = optional(list(object({
        name               = string
        rollout_percentage = number
      })), [])
    })), [])
    timewindow_filters = optional(list(object({
      start = optional(string)
      end   = optional(string)
    })), [])
    custom_filters = optional(list(object({
      name       = string
      parameters = optional(map(string), {})
    })), [])
    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for v in values(var.app_configuration_features) : (v.app_configuration_key == null) != (v.configuration_store_id == null)])
    error_message = "Each feature must set exactly one of app_configuration_key (a store created in this call) or configuration_store_id (an existing store)."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_features) : v.app_configuration_key == null ? true : contains(keys(var.app_configurations), v.app_configuration_key)])
    error_message = "One or more features reference an app_configuration_key that is not in app_configurations."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_features) : v.configuration_store_id == null ? true : try(provider::azurerm::parse_resource_id(v.configuration_store_id).resource_type, "") == "configurationStores"])
    error_message = "Each configuration_store_id must be an App Configuration store id of the form /subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.AppConfiguration/configurationStores/<name>."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_features) : v.percentage_filter_value == null ? true : (v.percentage_filter_value >= 0 && v.percentage_filter_value <= 100)])
    error_message = "percentage_filter_value must be between 0 and 100."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_features) : alltrue([for t in v.targeting_filters : t.default_rollout_percentage >= 0 && t.default_rollout_percentage <= 100 && alltrue([for g in t.groups : g.rollout_percentage >= 0 && g.rollout_percentage <= 100])])])
    error_message = "Targeting filter rollout percentages must be between 0 and 100."
  }

  validation {
    condition = alltrue([for v in values(var.app_configuration_features) : alltrue([
      for t in v.timewindow_filters :
      (t.start == null ? true : can(formatdate("YYYY", t.start))) && (t.end == null ? true : can(formatdate("YYYY", t.end)))
    ])])
    error_message = "Timewindow filter start and end must be RFC3339 timestamps (for example 2025-12-01T00:00:00Z); the provider rejects RFC1123 dates."
  }
}

variable "app_configuration_keys" {
  description = <<-EOT
    Configuration keys to write, keyed by a friendly name (the configuration key defaults to the map
    key). Each entry targets exactly one store: app_configuration_key references a store created in
    this call by its map key, configuration_store_id an existing store by id. type kv stores value
    directly (it lands in the store AND in Terraform state, so put secrets in Key Vault and use type
    vault with vault_key_reference instead). Writing keys needs the App Configuration Data Owner role
    on the store; a fresh grant is eventually consistent, so settle it (time_sleep) before the first
    write.
  EOT
  type = map(object({
    app_configuration_key  = optional(string)
    configuration_store_id = optional(string)

    key                 = optional(string)
    label               = optional(string)
    type                = optional(string, "kv")
    value               = optional(string)
    vault_key_reference = optional(string)
    content_type        = optional(string)
    locked              = optional(bool, false)
    tags                = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for v in values(var.app_configuration_keys) : (v.app_configuration_key == null) != (v.configuration_store_id == null)])
    error_message = "Each key must set exactly one of app_configuration_key (a store created in this call) or configuration_store_id (an existing store)."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_keys) : v.app_configuration_key == null ? true : contains(keys(var.app_configurations), v.app_configuration_key)])
    error_message = "One or more keys reference an app_configuration_key that is not in app_configurations."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_keys) : v.configuration_store_id == null ? true : try(provider::azurerm::parse_resource_id(v.configuration_store_id).resource_type, "") == "configurationStores"])
    error_message = "Each configuration_store_id must be an App Configuration store id of the form /subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.AppConfiguration/configurationStores/<name>."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_keys) : contains(["kv", "vault"], v.type)])
    error_message = "Each key type must be kv or vault."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_keys) : v.type == "vault" ? (v.vault_key_reference != null && v.value == null) : true])
    error_message = "A vault key must set vault_key_reference (the Key Vault secret identifier) and must not set value."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configuration_keys) : v.type == "kv" ? v.vault_key_reference == null : true])
    error_message = "A kv key must not set vault_key_reference; use type = \"vault\" for Key Vault references."
  }

  validation {
    condition = length(values(var.app_configuration_keys)) == length(distinct([
      for k, v in var.app_configuration_keys :
      "${coalesce(v.configuration_store_id, v.app_configuration_key, "invalid")}|${coalesce(v.key, k)}|${v.label == null ? "" : v.label}"
    ]))
    error_message = "Two or more entries write the same key and label to the same store."
  }
}

variable "app_configurations" {
  description = <<-EOT
    App Configuration stores to create, keyed by store name. Full azurerm_app_configuration surface:
    sku (free, developer, standard, premium), identity, customer-managed-key encryption, replicas
    (geo-replication, keyed by replica name), soft delete and purge protection, and the ARM data
    plane proxy settings.

    Secure defaults: local_auth_enabled false (access keys disabled, data plane is Entra ID only,
    which is also how this module writes keys and features). public_network_access defaults to
    Enabled because the store has no IP firewall: to lock it down set it to Disabled and reach the
    store through a private endpoint (private-endpoint module). Purge protection follows the
    provider default (off); soft delete (7 days) still protects deleted stores, and disposable
    stores stay reusable by name.

    Identity: each store gets a system-assigned identity unless identity is set.
    identity = { type = "None" } leaves a store with no identity (not with encryption);
    UserAssigned or "SystemAssigned, UserAssigned" take identity_ids.
  EOT
  type = map(object({
    sku                        = optional(string, "standard")
    local_auth_enabled         = optional(bool, false)
    public_network_access      = optional(string, "Enabled")
    purge_protection_enabled   = optional(bool, false)
    soft_delete_retention_days = optional(number, 7)

    data_plane_proxy_authentication_mode             = optional(string)
    data_plane_proxy_private_link_delegation_enabled = optional(bool)

    # Identity. Unset means SystemAssigned; type "None" means no identity.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    encryption = optional(object({
      key_vault_key_identifier = optional(string)
      identity_client_id       = optional(string)
    }))

    replicas = optional(map(object({
      location = string
    })), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for v in values(var.app_configurations) : contains(["free", "developer", "standard", "premium"], v.sku)])
    error_message = "Each sku must be one of free, developer, standard, or premium."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configurations) : contains(["Enabled", "Disabled"], v.public_network_access)])
    error_message = "public_network_access must be Enabled or Disabled."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configurations) : v.soft_delete_retention_days >= 1 && v.soft_delete_retention_days <= 7])
    error_message = "soft_delete_retention_days must be between 1 and 7."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configurations) : v.data_plane_proxy_authentication_mode == null ? true : contains(["Local", "Pass-through"], v.data_plane_proxy_authentication_mode)])
    error_message = "data_plane_proxy_authentication_mode must be Local or Pass-through."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configurations) : v.data_plane_proxy_private_link_delegation_enabled == true ? v.data_plane_proxy_authentication_mode == "Pass-through" : true])
    error_message = "data_plane_proxy_private_link_delegation_enabled requires data_plane_proxy_authentication_mode = Pass-through."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configurations) : v.sku == "free" || v.sku == "developer" ? (v.purge_protection_enabled == false && length(v.replicas) == 0 && v.encryption == null) : true])
    error_message = "Purge protection, replicas, and customer-managed-key encryption need the standard or premium sku."
  }

  validation {
    condition = alltrue([
      for v in values(var.app_configurations) :
      v.identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(v.identity.type, ""))
    ])
    error_message = "identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for v in values(var.app_configurations) : v.identity == null ? true : (
        strcontains(try(v.identity.type, ""), "UserAssigned") ? length(coalesce(try(v.identity.identity_ids, null), [])) > 0 : length(coalesce(try(v.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  validation {
    condition     = alltrue([for v in values(var.app_configurations) : v.encryption == null ? true : try(v.identity.type, "SystemAssigned") != "None"])
    error_message = "Customer-managed-key encryption needs an identity (the identity that reads the Key Vault key): leave identity unset (SystemAssigned) or give it a type other than None."
  }
}

variable "location" {
  description = "Azure region for the stores. Only needed when app_configurations is non-empty; a data-only call (keys and features against existing stores) can omit it."
  type        = string
  default     = null

  validation {
    condition     = length(var.app_configurations) == 0 || var.location != null
    error_message = "location is required when app_configurations is non-empty."
  }
}

variable "resource_group_id" {
  description = "Resource id of the resource group to create the stores in. The name and subscription are parsed from it (pass the rg module's ids output). Only needed when app_configurations is non-empty; a data-only call (keys and features against existing stores) can omit it."
  type        = string
  default     = null

  validation {
    condition     = var.resource_group_id == null ? length(var.app_configurations) == 0 : try(provider::azurerm::parse_resource_id(var.resource_group_id).resource_type, "") == "resourceGroups"
    error_message = "resource_group_id must be a resource group id of the form /subscriptions/<sub>/resourceGroups/<name>, and is required when app_configurations is non-empty."
  }
}

variable "tags" {
  description = "Tags applied to the stores."
  type        = map(string)
  default     = {}
}
