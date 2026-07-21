output "app_configuration_ids" {
  description = "The ids of the App Configuration stores."
  value       = module.app_configuration.ids
}

output "endpoints" {
  description = "The data-plane endpoints of the App Configuration stores."
  value       = module.app_configuration.endpoints
}
