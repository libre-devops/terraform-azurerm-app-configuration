provider "azurerm" {
  features {
    # Purge the soft-deleted store on destroy and recover a soft-deleted store on create, so
    # repeated example runs can reuse the same store name inside the soft-delete retention window.
    app_configuration {
      purge_soft_delete_on_destroy = true
      recover_soft_deleted         = true
    }
  }

  # azurerm 5 registers no resource providers by default, so name the ones this example needs.
  resource_providers_to_register = [
    "Microsoft.AppConfiguration",
    "Microsoft.Authorization",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
