output "app_configuration_ids_zipmap" {
  description = "Map of store name to its name and resource id."
  value       = module.app_configuration.app_configuration_ids_zipmap
}

output "endpoints" {
  description = "The data-plane endpoints of the App Configuration stores."
  value       = module.app_configuration.endpoints
}

output "feature_ids" {
  description = "The ids of the feature flags written to the store."
  value       = module.app_configuration_data.feature_ids
}

output "identities" {
  description = "The managed identities of the stores."
  value       = module.app_configuration.identities
}

output "key_ids" {
  description = "The ids of the configuration keys written to the store."
  value       = module.app_configuration_data.key_ids
}

output "replica_endpoints" {
  description = "The endpoints of the geo-replicas, per store."
  value       = module.app_configuration.replica_endpoints
}

output "tags" {
  description = "The tags applied to the resources."
  value       = module.tags.tags
}
