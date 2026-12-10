output "role_assignment_ids" {
  description = "Map of assignment key (resource_group/<role>, state_container, dns_zone, vnet_integration_subnet) to role assignment id."
  value       = { for k, ra in azurerm_role_assignment.agent : k => ra.id }
}

output "registry_identity_id" {
  description = "Resource id of the pull identity, or null when not created. Feeds registry.azure_registry_identity_id."
  value       = var.create_registry_identity ? azurerm_user_assigned_identity.registry[0].id : null
}

output "registry_identity_client_id" {
  description = "Client id of the pull identity, or null when not created. Feeds registry.azure_registry_identity_client_id."
  value       = var.create_registry_identity ? azurerm_user_assigned_identity.registry[0].client_id : null
}

output "registry_identity_principal_id" {
  description = "Principal (object) id of the pull identity, or null when not created."
  value       = var.create_registry_identity ? azurerm_user_assigned_identity.registry[0].principal_id : null
}
