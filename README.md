# scopes-azure-app

nullplatform scope that runs containerized applications on **Azure App Service** (Linux, custom container).

A developer picks memory, instances and a health check. The scope creates the App Service plan and the app, deploys releases with blue-green over a deployment slot, and answers the platform's instances, logs and metrics.

The scope ships as a **package**: a worker image built on [`worker-bridge`](https://gallery.ecr.aws/nullplatform/scopes/worker-bridge) with the scope baked in at `/app/pkg`. The agent runs the image and streams each action to it; nothing is cloned at runtime.

## What a scope is in Azure

| Azure resource | Created | Notes |
|---|---|---|
| App Service plan (Linux) | always | One per scope. The SKU comes from the memory the developer chose |
| Linux Web App | always | Serves a placeholder image until the first deployment |
| Autoscale setting | always | Pins the instance count (fixed) or scales on CPU, optionally memory (auto) |
| Deployment slot `staging` | during a blue-green deployment | Removed on finalize or rollback |
| CNAME, TXT, hostname binding, managed certificate | `network.azure_network = azure_dns` | `<application>-<scope>.<zone>` |
| VNet integration | when a subnet is configured | Outbound traffic of the app |
| Application Insights, Log Analytics, diagnostic settings, alerts | opt-in | See Observability below |

Everything lives in one OpenTofu state per scope, in an Azure Storage container, with the key `nullplatform/scopes/azure-apps/<namespace>/<application>/<scope>-<scope id>`.

## Lifecycle

| Action | What it does |
|---|---|
| `create-scope` | Applies the infrastructure with the placeholder image and sets the scope's domain |
| `update-scope` | Applies the new settings. Production keeps its release and app settings. Refused while a blue-green deployment is in progress |
| `delete-scope` | Destroys everything the scope created |
| `start-initial` | Puts the release in production and waits until it answers |
| `start-blue-green` | Creates the `staging` slot with the release. Production keeps its image, registry credentials and app settings |
| `switch-traffic` | Routes the requested percentage to the slot (`az webapp traffic-routing`), no OpenTofu |
| `finalize-blue-green` | Swaps the slot into production (no cold start), clears the routing and removes the slot |
| `rollback-deployment` | Clears the routing and removes the slot. Production is untouched |
| `delete-deployment` | Production goes back to the placeholder only if it still runs that deployment; a slot is removed only if it runs it; otherwise nothing changes |

Application parameters reach the app as app settings on each deployment. The scope stores no parameters of its own.

## What a developer chooses

Defined in [`azure-apps/specs/service-spec.json.tpl`](azure-apps/specs/service-spec.json.tpl):

| Field | Values | Default |
|---|---|---|
| Memory | 2, 4, 8, 16, 32 GB | 2 GB |
| Scaling | `fixed` (1 to 10 instances) or `auto` (min, max, CPU target, optional memory target) | fixed, 1 |
| Health check | path and minutes before an unhealthy instance is replaced | |
| WebSockets | on or off | off |
| Continuous delivery | branches that deploy automatically | off |

Memory maps to a plan SKU: 2 → S1, 4 → S2, 8 → P1v3, 16 → P2v3, 32 → P3v3. Every SKU is Standard or higher, because Free and Basic plans have no deployment slots.

## What the platform team configures

Per account, namespace or dimension, in the **scope configuration** ([`azure-apps/specs/scope-configuration.json.tpl`](azure-apps/specs/scope-configuration.json.tpl), provider category `scope-configurations`, slug `azure-app-service`):

| Section | Field | Default | Purpose |
|---|---|---|---|
| `provider` | `azure_subscription_id` | cloud provider | Subscription of the scopes |
| | `azure_resource_group` | required | Resource group that holds plans and apps |
| | `azure_location` | the resource group's | Region |
| | `azure_state_storage_account` | required | Storage account of the OpenTofu state |
| | `azure_state_container` | `tfstate` | Container of the state |
| | `azure_state_resource_group` | the scopes' | Resource group of the storage account |
| | `azure_state_auth` | `azuread` | `azuread` (agent identity) or `key` (`ARM_ACCESS_KEY`) |
| `network` | `azure_network` | `default_hostname` | `default_hostname` or `azure_dns` |
| | `azure_dns_zone_name`, `azure_dns_zone_resource_group` | cloud provider | Public DNS zone for `azure_dns` |
| | `azure_managed_certificate` | `true` | Free App Service managed certificate for the custom domain |
| | `azure_vnet_integration_subnet_id`, `azure_vnet_route_all` | | VNet integration |
| `registry` | `azure_registry_auth` | `credentials` | `credentials` (assets repository; sent only when the image is in the provider's `server`) or `managed_identity` |
| | `azure_registry_identity_id`, `azure_registry_identity_client_id` | | User-assigned identity with `AcrPull` |
| `runtime` | `container_port` | `8080` | Port the container listens on (`WEBSITES_PORT`) |
| | `always_on`, `system_identity`, `user_assigned_identity_ids` | `true`, `true`, `[]` | |
| | `application_identity` | `true` | Shared identity of the application in the environment (see [Application identity](#application-identity)) |
| | `sku_by_memory` | | Replaces the SKU of a memory size, e.g. `{"8": "P0v3"}` |
| `observability` | `application_insights`, `diagnostic_settings`, `alerts`, `alert_email_recipients`, `log_analytics_retention_days` | off, off, off, `[]`, `30` | |
| `deployment` | `wait_for_health`, `health_timeout_seconds` | `true`, `300` | Whether and how long a deployment waits for the release to answer |

Every field falls back to an environment variable of the agent, so an installation without a scope configuration still works (`AZURE_RESOURCE_GROUP`, `AZURE_LOCATION`, `TOFU_PROVIDER_STORAGE_ACCOUNT`, `TOFU_PROVIDER_CONTAINER`, ...).

Settings shared by every scope of the installation (HTTPS only, TLS 1.2, FTPS disabled, logging) are in [`azure-apps/values.yaml`](azure-apps/values.yaml) and can be replaced with an overrides directory, as can any workflow step.

## Application identity

Every scope of an application in one environment shares a user-assigned managed identity, which the scope attaches to the Web App and to the staging slot. Service links grant their roles to it, so a release has the same access in production and in the slot of a blue-green deployment. The system-assigned identity cannot do that: the slot has its own, and it changes each time the slot is created.

| | |
|---|---|
| Name | `np-<application id>-<environment>`, with the scope's `environment` dimension in lowercase |
| Where | The resource group and the location of the scopes |
| Tags | `application_id`, `environment` and the account, namespace and application of the scope |
| App setting | `AZURE_CLIENT_ID` is its client id, so `DefaultAzureCredential` and the other Azure SDKs pick it. An application parameter with that name wins |

The name and the two tags are a contract with the services that grant roles to the identity: a service may create it before the first scope exists, and the scope reuses it when the tags match.

- **Creation.** Any action that applies makes sure it exists. It is not in the OpenTofu state of a scope, because several scopes share it.
- **Removal.** `delete-scope` removes it only when no other scope of the application is left in the environment and the application has no service link left. A recreated identity has another principal id and silently loses its roles, so when in doubt it stays.
- **Requirements.** The scope needs the `environment` dimension, made of letters, digits and hyphens; without it `create-scope` fails and says so. Set `runtime.application_identity` to `false` to do without the identity.
- **Upgrading.** A scope created before this feature gets the identity and `AZURE_CLIENT_ID` on its next deployment. An application that relied on roles granted to the system-assigned identity must have them granted to the application identity first, or set `AZURE_CLIENT_ID` itself as a parameter.

## Azure identity of the agent

The scope logs `az` and OpenTofu in with the same identity, in this order:

1. Service principal: `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET`, `AZURE_TENANT_ID`
2. Workload identity: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_FEDERATED_TOKEN_FILE`
3. Managed identity: nothing set

The `ARM_*` names are accepted too. Client and tenant id fall back to the cloud provider configured in nullplatform.

The roles that identity needs are in [`azure-apps/specs/requirements/azure`](azure-apps/specs/requirements/azure), an OpenTofu module.

## Installation notes

### Pull images with a managed identity

With `registry.azure_registry_auth = credentials` the scope copies the credentials of the assets repository to every Web App. In most installations those are the credentials builds push with, so anyone who can read the configuration of a Web App could push to the registry. Use `credentials` only when the assets repository holds a pull-only token.

For Azure Container Registry, prefer `managed_identity`:

1. Apply [`azure-apps/specs/requirements/azure`](azure-apps/specs/requirements/azure) with `create_registry_identity = true`, `registry_identity_resource_group_name`, `registry_identity_location` and `container_registry_id`.
2. In the scope configuration set `azure_registry_auth = managed_identity`, and `azure_registry_identity_id` and `azure_registry_identity_client_id` to the module's outputs.

The Web App then shows `acrUseManagedIdentityCreds = true`. The app settings `DOCKER_REGISTRY_SERVER_USERNAME` and `DOCKER_REGISTRY_SERVER_PASSWORD` still exist, with empty values.

### App Service plan quota

`create-scope` fails on the plan with `401 Unauthorized` and `Operation cannot be completed without additional quota. Current Limit (<SKU> App Service instances): 0` when the subscription has no App Service quota for that SKU in that region. New subscriptions often have none in the most used regions, and the Quota API can report a limit that does not reflect it; raising it takes a support request.

To check a SKU and region without creating anything, validate a deployment of one `Microsoft.Web/serverfarms` (`kind: linux`, `reserved: true`) against the resource group; it answers `SubscriptionIsOverQuotaForSku` when there is no quota:

```bash
az rest --method post \
  --url "https://management.azure.com/subscriptions/<subscription>/resourcegroups/<resource group>/providers/Microsoft.Resources/deployments/quota-check/validate?api-version=2022-09-01" \
  --body @template.json
```

Two settings of the scope configuration work around it: `provider.azure_location`, which can differ from the region of the resource group, and `runtime.sku_by_memory`, which replaces the SKU of a memory size.

### Scope configuration in OpenTofu

When the scope configuration is saved, the API fills in the defaults of `network.azure_managed_certificate`, `network.azure_vnet_route_all`, `runtime.always_on`, `runtime.container_port`, `runtime.system_identity` and `runtime.user_assigned_identity_ids`. Declare them in the OpenTofu resource too, or every plan shows a change.

## Telemetry

| Request | Source |
|---|---|
| Instances | ARM: instances of production and of the `staging` slot |
| Logs | Kudu Docker logs of production and the slot, with filter, time range and pagination |
| Metrics | Azure Monitor: CPU, memory, health check status, request count, requests per minute, response time, error rate |

Telemetry uses REST with a management token cached between requests; it never runs `az` or OpenTofu with a service principal or workload identity.

## Repository layout

```
Dockerfile, entrypoint, service/   worker image and the dispatchers the agent calls
azure-apps/
  specs/                           service spec, actions, scope type, scope configuration
  specs/requirements/azure/        roles of the agent identity (OpenTofu)
  publish/                         stack that publishes the package (release CI only)
  values.yaml                      installation defaults
  deployment/                      workflows, scripts and OpenTofu modules
  scope/                           create, update, delete workflows
  instance/, log/, metric/         telemetry
  utils/                           configuration, Azure login, telemetry context
testing/                           shared test framework (git submodule)
```

## Development

```bash
git submodule update --init          # test framework
make test-unit                       # BATS unit tests
make test-tofu                       # OpenTofu tests of the modules
make test-integration                # full lifecycle against an Azure mock (Docker)
mise run build:image                 # build the worker image
```

`mise run run` starts a local agent that spawns the worker, for testing a change against a real organization. See the comments in [`mise.toml`](mise.toml).

The integration tests emulate the slot swap and the slot list with a small `az` shim ([`azure-apps/deployment/tests/integration/mocks/bin/az`](azure-apps/deployment/tests/integration/mocks/bin/az)), because the shared Azure mock does not implement them.

## Releasing

Merging to `main` with conventional commits opens a release pull request. Merging it builds and pushes the worker image, registers it as an artifact and publishes the package revision with [`azure-apps/publish`](azure-apps/publish).

## Upgrading from 0.0.1

This version does not adopt scopes created by 0.0.1.

- The App Service is created by `create-scope`, not by the first deployment, and `delete-deployment` no longer destroys it.
- The state key changed from one per deployment flow to one per scope.
- Subscription, resource group, state backend and DNS zone moved from agent variables and the cloud provider to the scope configuration.
- The 1 GB (F1) size was removed: it has no deployment slots.
- `finalize-blue-green` swaps slots instead of redeploying production.

Delete scopes created with 0.0.1 before installing this version, or import their resources into the new state.

## Not supported

- Windows apps and code (non-container) deployments
- Plans shared between scopes
- Private endpoints and access restrictions for inbound traffic
- Custom domains added by developers (the domain comes from the scope configuration)
- Scheduled scaling
- Storing parameters or secrets outside the platform (for example Key Vault references)
