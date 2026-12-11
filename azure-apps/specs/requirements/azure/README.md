# Azure requirements

OpenTofu module with what the Azure App Service scope needs before its first scope: the roles of the agent identity and, optionally, the identity the apps pull images with.

It creates no resource group, storage account, DNS zone or registry: it receives their ids.

## What it creates

| Resource | When | Scope of the role |
|---|---|---|
| `resource_group_roles` (default `Contributor`) | `create_role_assignments` | The resource group of the scopes |
| `Storage Blob Data Contributor` | `create_role_assignments` | The state container only |
| `DNS Zone Contributor` | `dns_zone_id` set | The DNS zone |
| `Network Contributor` | `vnet_integration_subnet_id` set | The subnet |
| User-assigned identity with `AcrPull` | `create_registry_identity` | The container registry |
| `Managed Identity Operator` | `create_registry_identity` and `create_role_assignments` | The pull identity, so the agent can attach it to apps |

`Contributor` on the resource group covers everything the scope creates, including the application identity it creates and attaches to the apps. A narrower candidate set is `Website Contributor`, `Monitoring Contributor`, `Managed Identity Contributor`, `Managed Identity Operator` and, with observability on, `Log Analytics Contributor` and `Application Insights Component Contributor`; it has not been verified end to end, so test it in a non-production subscription before relying on it.

## Usage

```hcl
module "azure_app_service_requirements" {
  source = "git::https://github.com/nullplatform/scopes-azure-app.git//azure-apps/specs/requirements/azure?ref=<version>"

  agent_principal_id       = "<object id of the agent identity>"
  resource_group_id        = azurerm_resource_group.apps.id
  state_storage_account_id = azurerm_storage_account.state.id
  state_container_name     = "tfstate"

  # network.azure_network = azure_dns
  dns_zone_id = azurerm_dns_zone.apps.id

  # registry.azure_registry_auth = managed_identity
  create_registry_identity              = true
  registry_identity_resource_group_name = azurerm_resource_group.apps.name
  registry_identity_location            = azurerm_resource_group.apps.location
  container_registry_id                 = azurerm_container_registry.main.id
}
```

The outputs `registry_identity_id` and `registry_identity_client_id` are the values of `registry.azure_registry_identity_id` and `registry.azure_registry_identity_client_id` in the scope configuration.

The identity that applies this module needs `User Access Administrator` or `Owner` on the targets, to create role assignments.

## Tests

```bash
tofu init -backend=false && tofu test
```
