{
  "name": "Azure App Service",
  "description": "Configuration for Azure App Service scopes (containers on App Service plans)",
  "category": "scope-configurations",
  "icon": "mdi:microsoft-azure",
  "visible_to": [
    "{{ env.Getenv "NRN" }}"
  ],
  "allow_dimensions": true,
  "schema": {
    "type": "object",
    "required": [
      "provider"
    ],
    "properties": {
      "provider": {
        "type": "object",
        "title": "Azure",
        "required": [
          "azure_subscription_id",
          "azure_resource_group",
          "azure_state_storage_account",
          "azure_state_container"
        ],
        "properties": {
          "azure_subscription_id": {
            "type": "string",
            "title": "Subscription ID",
            "description": "Azure subscription where the scopes are created"
          },
          "azure_resource_group": {
            "type": "string",
            "title": "Resource Group",
            "description": "Resource group that holds the App Service plans and apps of the scopes. It must exist."
          },
          "azure_location": {
            "type": "string",
            "title": "Location",
            "description": "Azure region of the scopes (e.g., eastus2). Leave empty to use the resource group's region."
          },
          "azure_state_storage_account": {
            "type": "string",
            "title": "State Storage Account",
            "description": "Storage account that holds the OpenTofu state of the scopes"
          },
          "azure_state_container": {
            "type": "string",
            "title": "State Container",
            "description": "Blob container for the OpenTofu state files",
            "default": "tfstate"
          },
          "azure_state_resource_group": {
            "type": "string",
            "title": "State Resource Group",
            "description": "Resource group of the state storage account. Leave empty when it is the same as the scopes' resource group."
          },
          "azure_state_auth": {
            "type": "string",
            "title": "State Backend Authentication",
            "description": "How OpenTofu authenticates to the state storage account. 'azuread' uses the agent identity (needs Storage Blob Data Contributor on the container); 'key' uses the account keys (shared-key access must be enabled).",
            "default": "azuread",
            "oneOf": [
              {
                "const": "azuread",
                "title": "Azure AD (agent identity)"
              },
              {
                "const": "key",
                "title": "Storage account key"
              }
            ]
          }
        }
      },
      "network": {
        "type": "object",
        "title": "Network",
        "properties": {
          "azure_network": {
            "type": "string",
            "title": "Domain",
            "description": "How each scope is reached",
            "default": "default_hostname",
            "oneOf": [
              {
                "const": "default_hostname",
                "title": "App Service hostname (*.azurewebsites.net)"
              },
              {
                "const": "azure_dns",
                "title": "Custom domain in an Azure DNS zone"
              }
            ]
          },
          "azure_dns_zone_name": {
            "type": "string",
            "title": "DNS Zone",
            "description": "Public Azure DNS zone (e.g., apps.example.com). Each scope gets <application>-<scope>.<zone>."
          },
          "azure_dns_zone_resource_group": {
            "type": "string",
            "title": "DNS Zone Resource Group",
            "description": "Resource group of the DNS zone"
          },
          "azure_managed_certificate": {
            "type": "boolean",
            "title": "Managed Certificate",
            "description": "Issue a free App Service managed certificate for the custom domain",
            "default": true
          },
          "azure_vnet_integration_subnet_id": {
            "type": "string",
            "title": "VNet Integration Subnet",
            "description": "Resource id of a subnet delegated to Microsoft.Web/serverFarms. The apps reach private resources through it. Leave empty for no VNet integration."
          },
          "azure_vnet_route_all": {
            "type": "boolean",
            "title": "Route All Outbound Traffic Through the VNet",
            "description": "When off, only private (RFC 1918) traffic goes through the VNet",
            "default": false
          }
        }
      },
      "registry": {
        "type": "object",
        "title": "Registry",
        "properties": {
          "azure_registry_auth": {
            "type": "string",
            "title": "Image Pull Authentication",
            "description": "How App Service pulls the application image",
            "default": "credentials",
            "oneOf": [
              {
                "const": "credentials",
                "title": "Registry credentials (assets repository provider)"
              },
              {
                "const": "managed_identity",
                "title": "Managed identity with AcrPull"
              }
            ]
          },
          "azure_registry_identity_id": {
            "type": "string",
            "title": "Pull Identity",
            "description": "Resource id of a user-assigned identity that has AcrPull on the registry"
          },
          "azure_registry_identity_client_id": {
            "type": "string",
            "title": "Pull Identity Client ID",
            "description": "Client id of the pull identity"
          }
        }
      },
      "runtime": {
        "type": "object",
        "title": "Runtime",
        "properties": {
          "container_port": {
            "type": "integer",
            "title": "Container Port",
            "description": "Port the application containers listen on",
            "default": 8080,
            "minimum": 1,
            "maximum": 65535
          },
          "always_on": {
            "type": "boolean",
            "title": "Always On",
            "description": "Keep the apps loaded so the first request after idle time is not slow",
            "default": true
          },
          "system_identity": {
            "type": "boolean",
            "title": "System-Assigned Identity",
            "description": "Give each app its own managed identity, to grant it access to Azure resources without secrets",
            "default": true
          },
          "application_identity": {
            "type": "boolean",
            "title": "Application Identity",
            "description": "Give the scopes of an application in one environment a shared managed identity (np-<application id>-<environment>), which service links grant access to. Requires the environment dimension",
            "default": true
          },
          "user_assigned_identity_ids": {
            "type": "array",
            "title": "User-Assigned Identities",
            "description": "Resource ids of user-assigned identities attached to every app",
            "items": {
              "type": "string"
            },
            "default": []
          },
          "sku_by_memory": {
            "type": "object",
            "title": "Plan SKU by Memory",
            "description": "Replace the plan SKU of a memory size. Defaults: 2 GB S1, 4 GB S2, 8 GB P1v3, 16 GB P2v3, 32 GB P3v3. Free and Basic SKUs are rejected: they have no deployment slots.",
            "properties": {
              "2": {
                "type": "string",
                "title": "2 GB"
              },
              "4": {
                "type": "string",
                "title": "4 GB"
              },
              "8": {
                "type": "string",
                "title": "8 GB"
              },
              "16": {
                "type": "string",
                "title": "16 GB"
              },
              "32": {
                "type": "string",
                "title": "32 GB"
              }
            }
          }
        }
      },
      "observability": {
        "type": "object",
        "title": "Observability",
        "properties": {
          "application_insights": {
            "type": "boolean",
            "title": "Application Insights",
            "description": "Create an Application Insights resource per scope and connect the app to it",
            "default": false
          },
          "diagnostic_settings": {
            "type": "boolean",
            "title": "Diagnostic Settings",
            "description": "Send the app's platform, HTTP and console logs to a Log Analytics workspace",
            "default": false
          },
          "log_analytics_retention_days": {
            "type": "integer",
            "title": "Log Analytics Retention (days)",
            "description": "Retention of the workspace created for Application Insights and diagnostic settings",
            "default": 30,
            "minimum": 30,
            "maximum": 730
          },
          "alerts": {
            "type": "boolean",
            "title": "Alerts",
            "description": "Create metric alerts per scope: HTTP 5xx, response time, CPU, memory and health check",
            "default": false
          },
          "alert_email_recipients": {
            "type": "array",
            "title": "Alert Recipients",
            "description": "Email addresses notified by the alerts",
            "items": {
              "type": "string",
              "format": "email"
            },
            "default": []
          }
        }
      },
      "deployment": {
        "type": "object",
        "title": "Deployment",
        "properties": {
          "wait_for_health": {
            "type": "boolean",
            "title": "Wait for the Release",
            "description": "A deployment waits until the new release answers on its health check path before it reports success",
            "default": true
          },
          "health_timeout_seconds": {
            "type": "integer",
            "title": "Health Timeout (seconds)",
            "description": "How long a deployment waits for the release to answer",
            "default": 300,
            "minimum": 30,
            "maximum": 1800
          }
        }
      }
    },
    "uiSchema": {
      "type": "VerticalLayout",
      "elements": [
        {
          "type": "Categorization",
          "elements": [
            {
              "type": "Category",
              "label": "Azure",
              "elements": [
                {
                  "type": "Control",
                  "scope": "#/properties/provider/properties/azure_subscription_id"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/provider/properties/azure_resource_group"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/provider/properties/azure_location"
                },
                {
                  "type": "Group",
                  "label": "OpenTofu state",
                  "elements": [
                    {
                      "type": "Control",
                      "scope": "#/properties/provider/properties/azure_state_storage_account"
                    },
                    {
                      "type": "Control",
                      "scope": "#/properties/provider/properties/azure_state_container"
                    },
                    {
                      "type": "Control",
                      "scope": "#/properties/provider/properties/azure_state_resource_group"
                    },
                    {
                      "type": "Control",
                      "scope": "#/properties/provider/properties/azure_state_auth"
                    }
                  ]
                }
              ]
            },
            {
              "type": "Category",
              "label": "Network",
              "elements": [
                {
                  "type": "Control",
                  "scope": "#/properties/network/properties/azure_network"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/network/properties/azure_dns_zone_name",
                  "rule": {
                    "effect": "SHOW",
                    "condition": {
                      "scope": "#/properties/network/properties/azure_network",
                      "schema": {
                        "const": "azure_dns"
                      }
                    }
                  }
                },
                {
                  "type": "Control",
                  "scope": "#/properties/network/properties/azure_dns_zone_resource_group",
                  "rule": {
                    "effect": "SHOW",
                    "condition": {
                      "scope": "#/properties/network/properties/azure_network",
                      "schema": {
                        "const": "azure_dns"
                      }
                    }
                  }
                },
                {
                  "type": "Control",
                  "scope": "#/properties/network/properties/azure_managed_certificate",
                  "rule": {
                    "effect": "SHOW",
                    "condition": {
                      "scope": "#/properties/network/properties/azure_network",
                      "schema": {
                        "const": "azure_dns"
                      }
                    }
                  }
                },
                {
                  "type": "Control",
                  "scope": "#/properties/network/properties/azure_vnet_integration_subnet_id"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/network/properties/azure_vnet_route_all"
                }
              ]
            },
            {
              "type": "Category",
              "label": "Registry",
              "elements": [
                {
                  "type": "Control",
                  "scope": "#/properties/registry/properties/azure_registry_auth"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/registry/properties/azure_registry_identity_id",
                  "rule": {
                    "effect": "SHOW",
                    "condition": {
                      "scope": "#/properties/registry/properties/azure_registry_auth",
                      "schema": {
                        "const": "managed_identity"
                      }
                    }
                  }
                },
                {
                  "type": "Control",
                  "scope": "#/properties/registry/properties/azure_registry_identity_client_id",
                  "rule": {
                    "effect": "SHOW",
                    "condition": {
                      "scope": "#/properties/registry/properties/azure_registry_auth",
                      "schema": {
                        "const": "managed_identity"
                      }
                    }
                  }
                }
              ]
            },
            {
              "type": "Category",
              "label": "Runtime",
              "elements": [
                {
                  "type": "Control",
                  "scope": "#/properties/runtime/properties/container_port"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/runtime/properties/always_on"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/runtime/properties/system_identity"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/runtime/properties/application_identity"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/runtime/properties/user_assigned_identity_ids"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/runtime/properties/sku_by_memory"
                }
              ]
            },
            {
              "type": "Category",
              "label": "Observability",
              "elements": [
                {
                  "type": "Control",
                  "scope": "#/properties/observability/properties/application_insights"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/observability/properties/diagnostic_settings"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/observability/properties/log_analytics_retention_days"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/observability/properties/alerts"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/observability/properties/alert_email_recipients",
                  "rule": {
                    "effect": "SHOW",
                    "condition": {
                      "scope": "#/properties/observability/properties/alerts",
                      "schema": {
                        "const": true
                      }
                    }
                  }
                }
              ]
            },
            {
              "type": "Category",
              "label": "Deployment",
              "elements": [
                {
                  "type": "Control",
                  "scope": "#/properties/deployment/properties/wait_for_health"
                },
                {
                  "type": "Control",
                  "scope": "#/properties/deployment/properties/health_timeout_seconds",
                  "rule": {
                    "effect": "SHOW",
                    "condition": {
                      "scope": "#/properties/deployment/properties/wait_for_health",
                      "schema": {
                        "const": true
                      }
                    }
                  }
                }
              ]
            }
          ]
        }
      ]
    }
  }
}
