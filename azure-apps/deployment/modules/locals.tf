# =============================================================================
# LOCALS - Computed values and defaults
# =============================================================================

locals {
  # Resource naming with fallbacks
  service_plan_name            = var.service_plan_name != "" ? var.service_plan_name : "${var.app_name}-plan"
  application_insights_name    = var.application_insights_name != "" ? var.application_insights_name : "${var.app_name}-insights"
  log_analytics_workspace_name = var.log_analytics_workspace_name != "" ? var.log_analytics_workspace_name : "${var.app_name}-logs"

  # Parse environment variables from JSON
  env_variables = jsondecode(var.parameter_json)

  # Construct custom domain FQDN
  custom_fqdn = var.enable_custom_domain ? (
    var.custom_subdomain == "@" ? var.dns_zone_name : "${var.custom_subdomain}.${var.dns_zone_name}"
  ) : ""

  # Common tags applied to all resources
  common_tags = merge(var.resource_tags, {
    managed_by = "terraform"
  })

  # Registry authentication: a user-assigned identity with AcrPull, or
  # credentials (only if provided; a public image needs neither).
  registry_uses_identity   = var.registry_identity_client_id != ""
  docker_registry_username = !local.registry_uses_identity && var.docker_registry_username != "" ? var.docker_registry_username : null
  docker_registry_password = !local.registry_uses_identity && var.docker_registry_password != "" ? var.docker_registry_password : null

  # az and the portal print resource ids with "resourcegroups" in lowercase,
  # which the provider does not parse as the id of a user-assigned identity.
  user_assigned_identity_ids = distinct([
    for id in concat(
      var.user_assigned_identity_ids,
      var.registry_identity_id != "" ? [var.registry_identity_id] : [],
      var.application_identity_id != "" ? [var.application_identity_id] : []
    ) : replace(id, "/(?i)/resourcegroups//", "/resourceGroups/")
  ])

  # With several identities on the app, the Azure SDKs need to be told which
  # one to use. An application parameter with the same name wins.
  application_identity_app_settings = var.application_identity_client_id != "" ? { AZURE_CLIENT_ID = var.application_identity_client_id } : {}

  # Staging slot docker image (defaults to production image if not specified)
  staging_docker_image = var.staging_docker_image != "" ? var.staging_docker_image : var.docker_image

  # The port the container listens on. An application parameter with the same
  # name wins. Null leaves it to App Service (the placeholder image).
  port_app_settings = var.container_port != null ? { WEBSITES_PORT = tostring(var.container_port) } : {}

  base_app_settings = {
    WEBSITES_ENABLE_APP_SERVICE_STORAGE = "false"
  }

  app_insights_settings = var.enable_application_insights ? {
    APPLICATIONINSIGHTS_CONNECTION_STRING      = azurerm_application_insights.main[0].connection_string
    ApplicationInsightsAgent_EXTENSION_VERSION = "~3"
    APPINSIGHTS_INSTRUMENTATIONKEY             = azurerm_application_insights.main[0].instrumentation_key
  } : {}

  # App settings of the release being deployed.
  app_settings = merge(
    local.port_app_settings,
    local.application_identity_app_settings,
    local.env_variables,
    local.base_app_settings,
    local.app_insights_settings
  )

  # Production keeps the settings it runs with while its image is preserved
  # (see remote_state.tf): new parameter values must reach it together with
  # the release that expects them, not before.
  production_app_settings = (
    local.preserving_production
    ? try(jsondecode(data.terraform_remote_state.current[0].outputs.production_app_settings), local.app_settings)
    : local.app_settings
  )

  # Staging slot app settings
  staging_app_settings = merge(
    local.app_settings,
    {
      SLOT_NAME = var.staging_slot_name
    }
  )

  # Instance count. The autoscale setting owns it (autoscaling.tf): a fixed
  # count is a profile whose minimum, default and maximum are that count.
  capacity_minimum = var.enable_autoscaling ? var.autoscale_min_instances : var.instance_count
  capacity_maximum = var.enable_autoscaling ? max(var.autoscale_max_instances, var.autoscale_min_instances) : var.instance_count
  capacity_default = var.enable_autoscaling ? var.autoscale_min_instances : var.instance_count

  # Identity type based on configuration
  identity_type = (
    var.enable_system_identity && length(local.user_assigned_identity_ids) > 0 ? "SystemAssigned, UserAssigned" :
    var.enable_system_identity ? "SystemAssigned" :
    length(local.user_assigned_identity_ids) > 0 ? "UserAssigned" :
    null
  )
}
