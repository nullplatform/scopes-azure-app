# Unit tests for specs/requirements/azure. Run: tofu test

mock_provider "azurerm" {
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/shared-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-app-service-acr-pull"
      client_id    = "11111111-1111-1111-1111-111111111111"
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }
}

variables {
  agent_principal_id       = "33333333-3333-3333-3333-333333333333"
  resource_group_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/apps-rg"
  state_storage_account_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/state-rg/providers/Microsoft.Storage/storageAccounts/tfstate"
}

run "default_assignments" {
  command = plan

  assert {
    condition     = sort(keys(azurerm_role_assignment.agent)) == tolist(["resource_group/Contributor", "state_container"])
    error_message = "By default the agent gets Contributor on the resource group and the state container role"
  }

  assert {
    condition     = azurerm_role_assignment.agent["state_container"].scope == "${var.state_storage_account_id}/blobServices/default/containers/tfstate"
    error_message = "The blob role must be scoped to the state container only"
  }

  assert {
    condition     = length(azurerm_user_assigned_identity.registry) == 0
    error_message = "No pull identity unless create_registry_identity is true"
  }
}

run "dns_zone_and_subnet_add_assignments" {
  command = plan

  variables {
    dns_zone_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/dns-rg/providers/Microsoft.Network/dnszones/apps.example.com"
    vnet_integration_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/net-rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/apps"
  }

  assert {
    condition     = azurerm_role_assignment.agent["dns_zone"].role_definition_name == "DNS Zone Contributor"
    error_message = "The DNS zone gets DNS Zone Contributor"
  }

  assert {
    condition     = azurerm_role_assignment.agent["vnet_integration_subnet"].role_definition_name == "Network Contributor"
    error_message = "The integration subnet gets Network Contributor"
  }
}

run "narrower_resource_group_roles" {
  command = plan

  variables {
    resource_group_roles = ["Website Contributor", "Web Plan Contributor", "Monitoring Contributor"]
  }

  assert {
    condition     = length([for k in keys(azurerm_role_assignment.agent) : k if startswith(k, "resource_group/")]) == 3
    error_message = "One assignment per resource group role"
  }
}

run "no_role_assignments" {
  command = plan

  variables {
    create_role_assignments = false
    agent_principal_id      = ""
  }

  assert {
    condition     = length(azurerm_role_assignment.agent) == 0
    error_message = "create_role_assignments = false creates none"
  }
}

run "registry_identity" {
  command = plan

  variables {
    create_registry_identity              = true
    registry_identity_resource_group_name = "shared-rg"
    registry_identity_location            = "eastus2"
    container_registry_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/shared-rg/providers/Microsoft.ContainerRegistry/registries/acr"
  }

  assert {
    condition     = azurerm_role_assignment.registry_pull[0].role_definition_name == "AcrPull"
    error_message = "The pull identity gets AcrPull on the registry"
  }

  assert {
    condition     = azurerm_role_assignment.agent_registry_identity[0].role_definition_name == "Managed Identity Operator"
    error_message = "The agent must be able to attach the pull identity to the apps"
  }
}

run "registry_identity_requires_its_inputs" {
  command = plan

  variables {
    create_registry_identity = true
  }

  expect_failures = [azurerm_user_assigned_identity.registry]
}

run "agent_principal_is_required" {
  command = plan

  variables {
    agent_principal_id = ""
  }

  expect_failures = [azurerm_role_assignment.agent]
}
