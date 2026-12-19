<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure App Configuration

Creates Azure App Configuration stores with their geo-replicas, configuration keys, and feature flags.

[![CI](https://github.com/libre-devops/terraform-azurerm-app-configuration/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-app-configuration/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-app-configuration?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-app-configuration/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-app-configuration)](./LICENSE)

---

## Overview

App Configuration stores keyed by name, covering the full `azurerm_app_configuration` surface (sku,
identity, customer-managed-key encryption, geo-replicas, soft delete and purge protection, ARM data
plane proxy) plus the data plane: **configuration keys** (`azurerm_app_configuration_key`) and
**feature flags** (`azurerm_app_configuration_feature`, with targeting, timewindow, custom, and
percentage filters). Secure by default: **access keys disabled** (`local_auth_enabled = false`, the
data plane is Entra ID only, which is also how this module writes keys and features), and a
**system-assigned managed identity** unless `identity` is set (`identity = { type = "None" }` for
none, or user-assigned identities with `identity_ids`). The store has no IP firewall, so
`public_network_access` defaults to Enabled; set it to Disabled and reach the store through the
`private-endpoint` module for network isolation. The resource group is passed by id.

Keys and features target a store created in the same call (by its map key) or an **existing** store
(by `configuration_store_id`). The split matters because writing the data plane needs the
**App Configuration Data Owner** role on the store, and a fresh grant is eventually consistent: a
consumer typically creates the store in one call, grants the role (`role-assignment` module plus a
`time_sleep`), then writes keys and features in a second, data-only call against the store id (which
needs no `resource_group_id` or `location`).

> A `kv` value lands in the store **and in Terraform state** in plain text (the provider has no
> write-only variant for App Configuration keys). Put secrets in Key Vault and reference them with
> `type = "vault"` and `vault_key_reference`; a check block warns when a kv key name looks like a
> credential.

## Usage

```hcl
module "app_configuration" {
  source  = "libre-devops/app-configuration/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  app_configurations = {
    "appcs-ldo-uks-prd-001" = {
      replicas = {
        "ukwest" = { location = "ukwest" }
      }
    }
  }

  app_configuration_keys = {
    "app/greeting" = {
      app_configuration_key = "appcs-ldo-uks-prd-001"
      value                 = "hello"
    }
  }
}
```

The inline `app_configuration_keys` form above only works when the applier already holds a data-plane
role on new stores' scope (for example an inherited subscription-level grant); otherwise use the
two-call pattern shown in [`examples/complete`](./examples/complete).

## Upgrading from 5.0.x to 5.1.0

**System-assigned identity.** Every store now gets a system-assigned managed identity unless
`identity` is set. An existing store that had no identity gets an in-place update that adds one on
the next apply; nothing is replaced. To keep a store without one, set `identity = { type = "None" }`
on it:

```hcl
app_configurations = {
  "appcs-ldo-uks-prd-001" = {
    identity = { type = "None" }
  }
}
```

A store that already sets `identity` plans as it did on 5.0.x. 5.1.0 also checks at plan time what
the provider or Azure refused at apply: `identity.type` must be `None`, `SystemAssigned`,
`UserAssigned` or `"SystemAssigned, UserAssigned"`, and `identity_ids` is required for a
`UserAssigned` type and not allowed for the others. Customer-managed-key `encryption` still needs an
identity, so it cannot be combined with `identity = { type = "None" }`.

## Examples

- [`examples/minimal`](./examples/minimal) - a single store with the secure defaults.
- [`examples/complete`](./examples/complete) - a store with a geo-replica and the default
  system-assigned identity, the App Configuration Data Owner grant with an RBAC settle, and a data-only second call
  writing keys (plain, JSON, locked, and optionally vault-referenced) and feature flags exercising
  every filter type.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just plan`, `just apply`, `just destroy`, `just e2e`, `just test`, and `just docs` (the
plan/apply/destroy recipes mirror the action, including the storage firewall dance; `just e2e`
applies an example then always destroys it, defaulting to `minimal`, so nothing is left running).
Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.
