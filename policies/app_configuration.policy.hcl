# The secure defaults of this module's App Configuration stores and keys. In an HCP Terraform or Terraform Enterprise
# policy set they check every azurerm_app_configuration and azurerm_app_configuration_key in a plan, whichever module
# or resource block it comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_app_configuration" "access_keys_off" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.local_auth_enabled == false
    error_message = "Set local_auth_enabled to false, so that the store's access keys stop working and only Microsoft Entra ID gives access to the data."
  }
}

resource_policy "azurerm_app_configuration_key" "secrets_in_key_vault" {
  enforcement_level = "advisory"

  # The keys whose name says they hold a secret.
  filter = core::anytrue([
    for word in ["password", "passwd", "secret", "token", "apikey", "api-key", "connectionstring", "connection-string", "connstr"] :
    core::contains_substring(core::lower(attrs.key), word)
  ])

  enforce {
    condition     = attrs.type == "vault"
    error_message = "Set type to vault and point vault_key_reference at a Key Vault secret, so that not everybody who can read the store or the Terraform state can read the secret. Ignore this if the value is not a secret."
  }
}
