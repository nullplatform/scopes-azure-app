variable "agent_principal_id" {
  description = "Object id of the nullplatform agent identity (service principal or managed identity) that receives the role assignments. Required when create_role_assignments is true."
  type        = string
  default     = ""
}

variable "agent_principal_type" {
  description = "Principal type of agent_principal_id: ServicePrincipal (also for managed identities), User or Group."
  type        = string
  default     = "ServicePrincipal"

  validation {
    condition     = contains(["ServicePrincipal", "User", "Group"], var.agent_principal_type)
    error_message = "agent_principal_type must be ServicePrincipal, User or Group."
  }
}

variable "create_role_assignments" {
  description = "Whether to create the agent's role assignments."
  type        = bool
  default     = true
}

variable "resource_group_id" {
  description = "Resource id of the resource group that holds the scopes' plans and apps (provider.azure_resource_group). Required when create_role_assignments is true."
  type        = string
  default     = ""
}

variable "resource_group_roles" {
  description = "Roles the agent gets on resource_group_id. Contributor covers everything the scope creates; see the README for a narrower set."
  type        = list(string)
  default     = ["Contributor"]
}

variable "state_storage_account_id" {
  description = "Resource id of the storage account that holds the scopes' OpenTofu state. Required when create_role_assignments is true."
  type        = string
  default     = ""
}

variable "state_container_name" {
  description = "Blob container of the scopes' OpenTofu state. The agent gets Storage Blob Data Contributor on this container only."
  type        = string
  default     = "tfstate"
}

variable "dns_zone_id" {
  description = "Resource id of the public Azure DNS zone the scopes write records into (network.azure_network = azure_dns). Empty when the scopes use the App Service hostname."
  type        = string
  default     = ""
}

variable "vnet_integration_subnet_id" {
  description = "Resource id of the subnet the apps integrate with (network.azure_vnet_integration_subnet_id). The agent gets Network Contributor on it, to join apps to it. Empty for no VNet integration."
  type        = string
  default     = ""
}

variable "create_registry_identity" {
  description = "Whether to create the user-assigned identity the apps pull images with (registry.azure_registry_auth = managed_identity)."
  type        = bool
  default     = false
}

variable "registry_identity_name" {
  description = "Name of the pull identity."
  type        = string
  default     = "id-app-service-acr-pull"
}

variable "registry_identity_resource_group_name" {
  description = "Resource group of the pull identity. Required when create_registry_identity is true."
  type        = string
  default     = ""
}

variable "registry_identity_location" {
  description = "Azure region of the pull identity. Required when create_registry_identity is true."
  type        = string
  default     = ""
}

variable "container_registry_id" {
  description = "Resource id of the Azure Container Registry the pull identity gets AcrPull on. Required when create_registry_identity is true."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags applied to the pull identity."
  type        = map(string)
  default     = {}
}
