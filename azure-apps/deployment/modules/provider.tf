terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 3.117, < 4.0"
    }
  }

  # storage_account_name, container_name, resource_group_name, key and the
  # authentication mode come from -backend-config (deployment/scripts/azure_setup).
  backend "azurerm" {}
}

# Subscription and identity come from the ARM_* environment variables that
# deployment/scripts/azure_setup exports.
provider "azurerm" {
  features {}
}
