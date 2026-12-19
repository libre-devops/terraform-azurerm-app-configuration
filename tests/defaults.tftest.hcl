# Plan-time tests for the module. The azurerm provider is mocked, so no credentials, no
# features block, and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"

  app_configurations = {
    "appcs-ldo-uks-tst-001" = {}
  }
}

run "creates_store_with_secure_defaults" {
  command = plan

  assert {
    condition     = azurerm_app_configuration.this["appcs-ldo-uks-tst-001"].sku == "standard"
    error_message = "The sku should default to standard."
  }

  assert {
    condition     = azurerm_app_configuration.this["appcs-ldo-uks-tst-001"].local_auth_enabled == false
    error_message = "Local auth (access keys) should default to disabled."
  }

  assert {
    condition     = azurerm_app_configuration.this["appcs-ldo-uks-tst-001"].soft_delete_retention_days == 7
    error_message = "Soft delete retention should default to 7 days."
  }

  assert {
    condition     = output.resource_group_name == "rg-ldo-uks-tst-001"
    error_message = "resource_group_name should be parsed from resource_group_id."
  }
}

run "creates_keys_and_features_against_in_call_store" {
  command = plan

  variables {
    app_configuration_keys = {
      "app/setting-one" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        value                 = "enabled"
      }
      "app/vault-backed" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        type                  = "vault"
        vault_key_reference   = "https://kv-ldo-uks-tst-001.vault.azure.net/secrets/app-secret"
      }
    }
    app_configuration_features = {
      "beta-banner" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        enabled               = true
        targeting_filters = [{
          default_rollout_percentage = 50
          users                      = ["user@example.com"]
          groups                     = [{ name = "insiders", rollout_percentage = 100 }]
        }]
      }
    }
  }

  assert {
    condition     = azurerm_app_configuration_key.this["app/setting-one"].key == "app/setting-one"
    error_message = "The configuration key should default to the map key."
  }

  assert {
    condition     = azurerm_app_configuration_key.this["app/vault-backed"].type == "vault"
    error_message = "Vault-type keys should pass the type through."
  }

  assert {
    condition     = azurerm_app_configuration_feature.this["beta-banner"].name == "beta-banner"
    error_message = "The feature name should default to the map key."
  }

  assert {
    condition     = length(azurerm_app_configuration_feature.this["beta-banner"].targeting_filter) == 1
    error_message = "Targeting filters should be rendered on the feature."
  }
}

run "data_only_call_needs_no_rg_or_location" {
  command = plan

  variables {
    resource_group_id  = null
    location           = null
    app_configurations = {}
    app_configuration_keys = {
      "external" = {
        configuration_store_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.AppConfiguration/configurationStores/appcs-ldo-uks-tst-ext"
        value                  = "from-outside"
      }
    }
  }

  assert {
    condition     = azurerm_app_configuration_key.this["external"].configuration_store_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.AppConfiguration/configurationStores/appcs-ldo-uks-tst-ext"
    error_message = "External keys should target the supplied configuration_store_id."
  }

  assert {
    condition     = output.resource_group_name == null && output.subscription_id == null
    error_message = "Parsed outputs should be null on a data-only call."
  }
}

run "renders_identity_encryption_and_replicas" {
  command = plan

  variables {
    app_configurations = {
      "appcs-ldo-uks-tst-002" = {
        sku = "premium"
        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uami-ldo-uks-tst-001"]
        }
        encryption = {
          key_vault_key_identifier = "https://kv-ldo-uks-tst-001.vault.azure.net/keys/appcs-cmk"
        }
        replicas = {
          "ukwest" = { location = "ukwest" }
        }
      }
    }
  }

  assert {
    condition     = one(azurerm_app_configuration.this["appcs-ldo-uks-tst-002"].identity).type == "UserAssigned"
    error_message = "The identity block should be rendered."
  }

  assert {
    condition     = one(azurerm_app_configuration.this["appcs-ldo-uks-tst-002"].encryption).key_vault_key_identifier == "https://kv-ldo-uks-tst-001.vault.azure.net/keys/appcs-cmk"
    error_message = "The encryption block should be rendered."
  }

  assert {
    condition     = length(azurerm_app_configuration.this["appcs-ldo-uks-tst-002"].replica) == 1
    error_message = "Replicas should be rendered."
  }
}

run "rejects_invalid_sku" {
  command = plan

  variables {
    app_configurations = {
      "appcs-bad" = { sku = "basic" }
    }
  }

  expect_failures = [var.app_configurations]
}

run "rejects_free_sku_with_replicas" {
  command = plan

  variables {
    app_configurations = {
      "appcs-bad" = {
        sku      = "free"
        replicas = { "ukwest" = { location = "ukwest" } }
      }
    }
  }

  expect_failures = [var.app_configurations]
}

run "rejects_bad_retention" {
  command = plan

  variables {
    app_configurations = {
      "appcs-bad" = { soft_delete_retention_days = 30 }
    }
  }

  expect_failures = [var.app_configurations]
}

run "rejects_encryption_without_identity" {
  command = plan

  variables {
    app_configurations = {
      "appcs-bad" = {
        identity   = { type = "None" }
        encryption = { key_vault_key_identifier = "https://kv.vault.azure.net/keys/k" }
      }
    }
  }

  expect_failures = [var.app_configurations]
}

run "rejects_stores_without_resource_group" {
  command = plan

  variables {
    resource_group_id  = null
    location           = "uksouth"
    app_configurations = { "appcs-bad" = {} }
  }

  expect_failures = [var.resource_group_id]
}

run "rejects_key_with_both_store_references" {
  command = plan

  variables {
    app_configuration_keys = {
      "bad" = {
        app_configuration_key  = "appcs-ldo-uks-tst-001"
        configuration_store_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.AppConfiguration/configurationStores/appcs-ldo-uks-tst-ext"
        value                  = "x"
      }
    }
  }

  expect_failures = [var.app_configuration_keys]
}

run "rejects_key_with_unknown_store_key" {
  command = plan

  variables {
    app_configuration_keys = {
      "bad" = {
        app_configuration_key = "appcs-does-not-exist"
        value                 = "x"
      }
    }
  }

  expect_failures = [var.app_configuration_keys]
}

run "rejects_vault_key_without_reference" {
  command = plan

  variables {
    app_configuration_keys = {
      "bad" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        type                  = "vault"
      }
    }
  }

  expect_failures = [var.app_configuration_keys]
}

run "rejects_duplicate_key_and_label_on_same_store" {
  command = plan

  variables {
    app_configuration_keys = {
      "one" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        key                   = "app/shared"
        value                 = "a"
      }
      "two" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        key                   = "app/shared"
        value                 = "b"
      }
    }
  }

  expect_failures = [var.app_configuration_keys]
}

run "rejects_feature_with_bad_percentage" {
  command = plan

  variables {
    app_configuration_features = {
      "bad" = {
        app_configuration_key   = "appcs-ldo-uks-tst-001"
        percentage_filter_value = 250
      }
    }
  }

  expect_failures = [var.app_configuration_features]
}

run "warns_on_credential_looking_kv_key" {
  command = plan

  variables {
    app_configuration_keys = {
      "app/db-password" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        value                 = "hunter2"
      }
    }
  }

  expect_failures = [check.secrets_belong_in_key_vault]
}

run "warns_on_local_auth_enabled" {
  command = plan

  variables {
    app_configurations = {
      "appcs-ldo-uks-tst-003" = { local_auth_enabled = true }
    }
  }

  expect_failures = [check.prefer_entra_id_data_plane]
}

run "rejects_non_rfc3339_timewindow" {
  command = plan

  variables {
    app_configuration_features = {
      "bad" = {
        app_configuration_key = "appcs-ldo-uks-tst-001"
        timewindow_filters = [{
          start = "Mon, 01 Dec 2025 00:00:00 GMT"
        }]
      }
    }
  }

  expect_failures = [var.app_configuration_features]
}

# Every store gets a system-assigned identity unless the caller says otherwise.
run "identity_defaults_to_system_assigned" {
  command = plan

  assert {
    condition     = one(azurerm_app_configuration.this["appcs-ldo-uks-tst-001"].identity).type == "SystemAssigned"
    error_message = "A store without identity should get a system-assigned identity."
  }
}

run "identity_none_omits_the_identity_block" {
  command = plan

  variables {
    app_configurations = {
      "appcs-ldo-uks-tst-001" = { identity = { type = "None" } }
    }
  }

  assert {
    condition     = length(azurerm_app_configuration.this["appcs-ldo-uks-tst-001"].identity) == 0
    error_message = "identity = { type = \"None\" } should omit the identity block."
  }

  assert {
    condition     = output.identities["appcs-ldo-uks-tst-001"] == null
    error_message = "The identities output should be null for a store with identity None."
  }
}

run "rejects_an_unknown_identity_type" {
  command = plan

  variables {
    app_configurations = {
      "appcs-ldo-uks-tst-001" = { identity = { type = "Systemassigned" } }
    }
  }

  expect_failures = [var.app_configurations]
}

run "rejects_user_assigned_identity_without_identity_ids" {
  command = plan

  variables {
    app_configurations = {
      "appcs-ldo-uks-tst-001" = { identity = { type = "UserAssigned" } }
    }
  }

  expect_failures = [var.app_configurations]
}
