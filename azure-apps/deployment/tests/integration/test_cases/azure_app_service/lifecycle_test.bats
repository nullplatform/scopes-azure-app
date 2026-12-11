#!/usr/bin/env bats
# =============================================================================
# Integration test: the whole life of an Azure App Service scope
#
# One scope, in order, against the Azure mock:
#   scope create -> first deployment -> blue-green -> traffic -> finalize ->
#   blue-green -> rollback -> delete deployments -> scope update -> scope delete
#
# The tests share the scope, so each one starts where the previous one ended.
# =============================================================================

TEST_APP_NAME="tools-automation-development-tools-7"
TEST_SUBSCRIPTION_ID="mock-subscription-id"
TEST_RESOURCE_GROUP="test-resource-group"
TEST_PLACEHOLDER_IMAGE="mcr.microsoft.com/appsvc/staticsite:latest"
TEST_IMAGE_V1="myregistry.azurecr.io/tools/automation:v1.0.0"
TEST_IMAGE_V2="myregistry.azurecr.io/tools/automation:v2.0.0"
TEST_IMAGE_V3="myregistry.azurecr.io/tools/automation:v3.0.0"
TEST_APPLICATION_IDENTITY="np-4-development"

setup_file() {
  source "${PROJECT_ROOT}/testing/integration_helpers.sh"
  source "${PROJECT_ROOT}/testing/assertions.sh"
  integration_setup --cloud-provider azure
  clear_mocks
}

teardown_file() {
  source "${PROJECT_ROOT}/testing/integration_helpers.sh"
  clear_mocks
  integration_teardown
}

setup() {
  source "${PROJECT_ROOT}/testing/integration_helpers.sh"
  source "${PROJECT_ROOT}/testing/assertions.sh"
  source "${BATS_TEST_DIRNAME}/app_service_assertions.bash"

  clear_mocks
  load_context "azure-apps/deployment/tests/integration/resources/context_integration.json"

  export SERVICE_PATH="$INTEGRATION_MODULE_ROOT/azure-apps"
  export CUSTOM_TOFU_MODULES="$INTEGRATION_MODULE_ROOT/testing/azure-mock-provider,$INTEGRATION_MODULE_ROOT/azure-apps/deployment/tests/integration/mocks/tofu"
  export PATH="$INTEGRATION_MODULE_ROOT/azure-apps/deployment/tests/integration/mocks/bin:$PATH"

  # No scope configuration in the mocked platform: the agent's environment
  # carries the installation, which is the fallback every field has.
  export AZURE_RESOURCE_GROUP="$TEST_RESOURCE_GROUP"
  export AZURE_LOCATION="eastus"
  export TOFU_PROVIDER_STORAGE_ACCOUNT="devstoreaccount1"
  export TOFU_PROVIDER_CONTAINER="tfstate"
  export TOFU_PROVIDER_STATE_AUTH="key"
  export ARM_CLIENT_SECRET="mock-client-secret"
  # Nothing listens on the mock's hostnames.
  export WAIT_FOR_HEALTH="false"
  # The identities the az of these tests keeps, shared by the tests of the file.
  export AZ_IDENTITY_STORE="$BATS_FILE_TMPDIR/identities"

  local mocks_dir="azure-apps/deployment/tests/integration/mocks/"
  mock_request "PATCH" "/scope/7" "$mocks_dir/scope/patch.json"
  mock_request "GET" "/provider_specification" "$mocks_dir/azure-provider/list_provider_spec.json"
  mock_request "GET" "/provider" "$mocks_dir/azure-provider/list_provider.json"

  curl -s -X PUT "${AZURE_MOCK_ENDPOINT}/tfstate?restype=container" \
    -H "Host: devstoreaccount1.blob.core.windows.net" \
    -H "x-ms-version: 2021-06-08" >/dev/null 2>&1 || true
}

deploy_image() {
  export CONTEXT=$(echo "$CONTEXT" | jq --arg url "$1" --argjson id "$2" '.asset.url = $url | .deployment.id = $id')
}

assert_production_runs() {
  assert_web_app_docker_image "$TEST_APP_NAME" "$TEST_SUBSCRIPTION_ID" "$TEST_RESOURCE_GROUP" "$1"
}

assert_staging_runs() {
  assert_deployment_slot_docker_image "$TEST_APP_NAME" "staging" "$TEST_SUBSCRIPTION_ID" "$TEST_RESOURCE_GROUP" "$1"
}

assert_no_staging_slot() {
  assert_deployment_slot_not_exists "$TEST_APP_NAME" "staging" "$TEST_SUBSCRIPTION_ID" "$TEST_RESOURCE_GROUP"
}

@test "scope create: the App Service exists, serving the placeholder" {
  export CONTEXT=$(echo "$CONTEXT" | jq 'del(.asset, .deployment)')

  run_workflow "azure-apps/scope/workflows/create.yaml"

  assert_azure_app_service_configured "$TEST_APP_NAME" "$TEST_SUBSCRIPTION_ID" "$TEST_RESOURCE_GROUP" "S2"
  assert_production_runs "$TEST_PLACEHOLDER_IMAGE"
  assert_no_staging_slot
  assert_equal "$(jq -r '.tags.application_id + "/" + .tags.environment' "$AZ_IDENTITY_STORE/$TEST_APPLICATION_IDENTITY.json")" "4/development"
}

@test "first deployment: production runs the release" {
  deploy_image "$TEST_IMAGE_V1" 8

  run_workflow "azure-apps/deployment/workflows/initial.yaml"

  assert_production_runs "$TEST_IMAGE_V1"
  assert_no_staging_slot
}

@test "blue-green: the release goes to the staging slot, production keeps running the previous one" {
  deploy_image "$TEST_IMAGE_V2" 9

  run_workflow "azure-apps/deployment/workflows/blue_green.yaml"

  assert_production_runs "$TEST_IMAGE_V1"
  assert_staging_runs "$TEST_IMAGE_V2"
}

@test "switch traffic: moves the requested percentage and changes nothing else" {
  deploy_image "$TEST_IMAGE_V2" 9
  export CONTEXT=$(echo "$CONTEXT" | jq '.deployment.strategy_data.desired_switched_traffic = 50')

  run_workflow "azure-apps/deployment/workflows/switch_traffic.yaml"

  assert_production_runs "$TEST_IMAGE_V1"
  assert_staging_runs "$TEST_IMAGE_V2"
}

@test "finalize: production runs the new release and the slot is gone" {
  deploy_image "$TEST_IMAGE_V2" 9

  run_workflow "azure-apps/deployment/workflows/finalize.yaml"

  assert_production_runs "$TEST_IMAGE_V2"
  assert_no_staging_slot
}

@test "rollback: the slot of an abandoned blue-green is removed and production is untouched" {
  deploy_image "$TEST_IMAGE_V3" 10
  run_workflow "azure-apps/deployment/workflows/blue_green.yaml"
  assert_staging_runs "$TEST_IMAGE_V3"

  run_workflow "azure-apps/deployment/workflows/rollback.yaml"

  assert_production_runs "$TEST_IMAGE_V2"
  assert_no_staging_slot
}

@test "delete deployment: an old deployment changes nothing" {
  deploy_image "$TEST_IMAGE_V1" 8

  run_workflow "azure-apps/deployment/workflows/delete.yaml"

  assert_production_runs "$TEST_IMAGE_V2"
}

@test "scope update: a new size is applied and production keeps its release" {
  export CONTEXT=$(echo "$CONTEXT" | jq 'del(.asset, .deployment) | .scope.capabilities.memory = 8')

  run_workflow "azure-apps/scope/workflows/update.yaml"

  assert_azure_app_service_configured "$TEST_APP_NAME" "$TEST_SUBSCRIPTION_ID" "$TEST_RESOURCE_GROUP" "P1v3"
  assert_production_runs "$TEST_IMAGE_V2"
}

@test "delete deployment: the one production runs goes back to the placeholder, the App Service stays" {
  deploy_image "$TEST_IMAGE_V2" 9
  export CONTEXT=$(echo "$CONTEXT" | jq '.scope.capabilities.memory = 8')

  run_workflow "azure-apps/deployment/workflows/delete.yaml"

  assert_azure_app_service_configured "$TEST_APP_NAME" "$TEST_SUBSCRIPTION_ID" "$TEST_RESOURCE_GROUP" "P1v3"
  assert_production_runs "$TEST_PLACEHOLDER_IMAGE"
}

@test "scope delete: everything the scope created is destroyed" {
  export CONTEXT=$(echo "$CONTEXT" | jq 'del(.asset, .deployment)')

  # No other scope and no service link of the application is left.
  mock_request "GET" "/scope" "azure-apps/deployment/tests/integration/mocks/application-identity/empty_list.json"
  mock_request "GET" "/link" "azure-apps/deployment/tests/integration/mocks/application-identity/empty_list.json"

  run_workflow "azure-apps/scope/workflows/delete.yaml"

  assert_azure_app_service_not_configured "$TEST_APP_NAME" "$TEST_SUBSCRIPTION_ID" "$TEST_RESOURCE_GROUP"
  [ ! -f "$AZ_IDENTITY_STORE/$TEST_APPLICATION_IDENTITY.json" ]
}
