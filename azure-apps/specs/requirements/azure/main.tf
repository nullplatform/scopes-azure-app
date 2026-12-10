################################################################################
# Azure App Service scope — Azure requirements
#
# What the scope expects to exist before its first scope is created and never
# creates itself: the agent identity's role assignments and, optionally, the
# identity the apps pull images with. The outputs feed the scope configuration
# of each environment.
#
# The resource group, the state storage account, the DNS zone and the container
# registry stay with the customer's infrastructure layer: this module only
# takes their ids.
################################################################################

locals {
  resource_group_assignments = {
    for role in var.resource_group_roles :
    "resource_group/${role}" => { scope = var.resource_group_id, role = role }
  }

  role_assignments = !var.create_role_assignments ? {} : merge(
    local.resource_group_assignments,
    {
      state_container = {
        scope = "${var.state_storage_account_id}/blobServices/default/containers/${var.state_container_name}"
        role  = "Storage Blob Data Contributor"
      }
    },
    var.dns_zone_id != "" ? {
      dns_zone = { scope = var.dns_zone_id, role = "DNS Zone Contributor" }
    } : {},
    var.vnet_integration_subnet_id != "" ? {
      vnet_integration_subnet = { scope = var.vnet_integration_subnet_id, role = "Network Contributor" }
    } : {},
  )
}

resource "azurerm_role_assignment" "agent" {
  for_each = local.role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = var.agent_principal_id
  principal_type       = var.agent_principal_type

  lifecycle {
    precondition {
      condition     = var.agent_principal_id != ""
      error_message = "agent_principal_id is required when create_role_assignments is true (the object id of the agent's service principal or managed identity)."
    }

    precondition {
      condition     = var.resource_group_id != "" && var.state_storage_account_id != ""
      error_message = "resource_group_id and state_storage_account_id are required when create_role_assignments is true."
    }
  }
}

# =============================================================================
# Pull identity: one user-assigned identity with AcrPull, attached to every
# app, so no registry password reaches App Service.
# =============================================================================
resource "azurerm_user_assigned_identity" "registry" {
  count = var.create_registry_identity ? 1 : 0

  name                = var.registry_identity_name
  resource_group_name = var.registry_identity_resource_group_name
  location            = var.registry_identity_location
  tags                = var.tags

  lifecycle {
    precondition {
      condition     = var.registry_identity_resource_group_name != "" && var.registry_identity_location != "" && var.container_registry_id != ""
      error_message = "registry_identity_resource_group_name, registry_identity_location and container_registry_id are required when create_registry_identity is true."
    }
  }
}

resource "azurerm_role_assignment" "registry_pull" {
  count = var.create_registry_identity ? 1 : 0

  scope                = var.container_registry_id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.registry[0].principal_id
  # The identity is created in the same apply: without the explicit type, ARM
  # looks the principal up in Entra ID, which may not have replicated it yet.
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# Attaching a user-assigned identity to an app is an action on the identity.
resource "azurerm_role_assignment" "agent_registry_identity" {
  count = var.create_registry_identity && var.create_role_assignments ? 1 : 0

  scope                = azurerm_user_assigned_identity.registry[0].id
  role_definition_name = "Managed Identity Operator"
  principal_id         = var.agent_principal_id
  principal_type       = var.agent_principal_type
}
