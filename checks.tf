# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# Access keys are a second, unaudited credential for the store; the module and its consumers work
# against the Entra ID data plane, so local auth is usually only on by accident.
check "prefer_entra_id_data_plane" {
  assert {
    condition     = alltrue([for v in values(var.app_configurations) : v.local_auth_enabled == false])
    error_message = "One or more stores enable local auth (access keys). Prefer the Entra ID data plane; keys bypass RBAC and rotate poorly."
  }
}

# A kv value lands in the store and in Terraform state in plain text. Anything that looks like a
# credential belongs in Key Vault, referenced with type = "vault".
check "secrets_belong_in_key_vault" {
  assert {
    condition = alltrue([
      for k, v in var.app_configuration_keys :
      v.type == "kv" ? !can(regex("(?i)(password|passwd|secret|token|apikey|api-key|connectionstring|connection-string|connstr)", coalesce(v.key, k))) : true
    ])
    error_message = "One or more kv entries have a credential-looking key name. kv values land in the store and in Terraform state; store the secret in Key Vault and use type = \"vault\" with vault_key_reference."
  }
}
