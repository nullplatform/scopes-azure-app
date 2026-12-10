# =============================================================================
# REMOTE STATE - What production runs today
# =============================================================================
# An action hands the module one container (image, registry and how to pull
# from it) and one set of app settings: the ones of the release being
# deployed, or the placeholder when there is no release. Production must not
# always take them: a blue-green deployment puts the release in the staging
# slot, and a rollback or a scope update leave production as it is. With
# preserve_production_image the module reads its own last state and keeps
# production's container and app settings from it.

data "terraform_remote_state" "current" {
  count   = var.preserve_production_image && var.backend_storage_account_name != "" ? 1 : 0
  backend = "azurerm"

  config = {
    storage_account_name = var.backend_storage_account_name
    container_name       = var.backend_container_name
    resource_group_name  = var.backend_resource_group_name
    key                  = var.state_key
    use_azuread_auth     = var.backend_use_azuread_auth
  }
}

locals {
  # The container of the action: the release, or the placeholder.
  release_container = {
    image              = var.docker_image
    registry_url       = var.docker_registry_url
    registry_username  = local.docker_registry_username
    registry_password  = local.docker_registry_password
    identity_client_id = local.registry_uses_identity ? var.registry_identity_client_id : null
  }

  # Null when there is no state yet or preserve mode is off: try() also covers
  # the data source not existing at all.
  current_production_container = try(jsondecode(data.terraform_remote_state.current[0].outputs.production_container), null)

  preserving_production = var.preserve_production_image && local.current_production_container != null

  production_container = local.preserving_production ? local.current_production_container : local.release_container
}
