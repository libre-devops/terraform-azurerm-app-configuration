output "app_configuration_ids_zipmap" {
  description = "Map of store name to an object of its name and resource id, for easy composition."
  value       = { for k, v in azurerm_app_configuration.this : k => { name = v.name, id = v.id } }
}

output "app_configurations" {
  description = "Map of store name to its useful (non-sensitive) attributes."
  value = {
    for k, v in azurerm_app_configuration.this : k => {
      id                       = v.id
      name                     = v.name
      endpoint                 = v.endpoint
      sku                      = v.sku
      local_auth_enabled       = v.local_auth_enabled
      public_network_access    = v.public_network_access
      purge_protection_enabled = v.purge_protection_enabled
    }
  }
}

output "endpoints" {
  description = "Map of store name to its data-plane endpoint URL."
  value       = { for k, v in azurerm_app_configuration.this : k => v.endpoint }
}

output "feature_ids" {
  description = "Map of feature entry key to its resource id."
  value       = { for k, v in azurerm_app_configuration_feature.this : k => v.id }
}

output "identities" {
  description = "Map of store name to its managed identity (type, identity_ids, principal_id, tenant_id): the system-assigned identity every store has by default, null where identity is None."
  value       = { for k, v in azurerm_app_configuration.this : k => length(v.identity) > 0 ? one(v.identity) : null }
}

output "ids" {
  description = "Map of store name to resource id."
  value       = { for k, v in azurerm_app_configuration.this : k => v.id }
}

output "key_ids" {
  description = "Map of key entry key to its resource id."
  value       = { for k, v in azurerm_app_configuration_key.this : k => v.id }
}

output "primary_read_keys" {
  description = "Map of store name to its primary read access key (id, secret, connection_string). Empty objects when local auth is disabled."
  value       = { for k, v in azurerm_app_configuration.this : k => v.primary_read_key }
  sensitive   = true
}

output "primary_write_keys" {
  description = "Map of store name to its primary write access key (id, secret, connection_string). Empty objects when local auth is disabled."
  value       = { for k, v in azurerm_app_configuration.this : k => v.primary_write_key }
  sensitive   = true
}

output "replica_endpoints" {
  description = "Map of store name to a map of replica name to replica endpoint URL."
  value       = { for k, v in azurerm_app_configuration.this : k => { for r in v.replica : r.name => r.endpoint } }
}

output "resource_group_name" {
  description = "Resource group name parsed from resource_group_id, null on a data-only call."
  value       = local.resource_group_name
}

output "secondary_read_keys" {
  description = "Map of store name to its secondary read access key (id, secret, connection_string). Empty objects when local auth is disabled."
  value       = { for k, v in azurerm_app_configuration.this : k => v.secondary_read_key }
  sensitive   = true
}

output "secondary_write_keys" {
  description = "Map of store name to its secondary write access key (id, secret, connection_string). Empty objects when local auth is disabled."
  value       = { for k, v in azurerm_app_configuration.this : k => v.secondary_write_key }
  sensitive   = true
}

output "subscription_id" {
  description = "Subscription id parsed from resource_group_id, null on a data-only call."
  value       = var.resource_group_id != null ? local.rg.subscription_id : null
}
