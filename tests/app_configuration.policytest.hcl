policytest {
  targets = ["app_configuration.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "azurerm_app_configuration" "module_defaults" {
  attrs = {
    local_auth_enabled = false
  }
}

resource "azurerm_app_configuration" "access_keys_on" {
  expect_failure = true
  attrs = {
    local_auth_enabled = true
  }
}

# What the module builds for a key with only a name and a value. It is not named like a secret.
resource "azurerm_app_configuration_key" "module_defaults" {
  attrs = {
    key  = "app/greeting"
    type = "kv"
  }
}

resource "azurerm_app_configuration_key" "secret_in_key_vault" {
  attrs = {
    key  = "app/database-password"
    type = "vault"
  }
}

resource "azurerm_app_configuration_key" "secret_in_plain_text" {
  expect_failure = true
  attrs = {
    key  = "app/database-password"
    type = "kv"
  }
}

# The case of the name does not matter.
resource "azurerm_app_configuration_key" "connection_string_in_plain_text" {
  expect_failure = true
  attrs = {
    key  = "App:ConnectionString"
    type = "kv"
  }
}
