#!/usr/bin/env bats
# Unit tests for utils/telemetry_context, utils/scope_configuration and
# utils/azure_context: what every telemetry request resolves before its script.

load ../../../deployment/tests/resources/telemetry_helper

setup() {
  telemetry_setup
  export CONTEXT='{"arguments":{"scope_id":"7","application_id":"4","deployment_id":"8"},"scope":{"id":7,"slug":"development-tools","nrn":"organization=1:account=2:namespace=3:application=4:scope=7","dimensions":{"environment":"development"}},"tags":{"namespace":"tools","application":"automation"}}'
}
teardown() { telemetry_teardown; }

load_context() {
  source "$SERVICE_PATH/utils/telemetry_context"
  source "$SERVICE_PATH/utils/azure_context"
}

@test "telemetry_context: reads ids, slugs, NRN and dimensions from the notification" {
  source "$SERVICE_PATH/utils/telemetry_context"

  assert_equal "$SCOPE_ID" "7"
  assert_equal "$APPLICATION_ID" "4"
  assert_equal "$DEPLOYMENT_ID" "8"
  assert_equal "$SCOPE_SLUG" "development-tools"
  assert_equal "$NS_SLUG" "tools"
  assert_equal "$APP_SLUG" "automation"
  assert_equal "$SCOPE_NRN" "organization=1:account=2:namespace=3:application=4:scope=7"
  assert_equal "$SCOPE_DIMENSIONS" "environment:development"
}

@test "telemetry_context: takes the first value of an array argument" {
  CONTEXT=$(echo "$CONTEXT" | jq -c '.arguments.scope_id = ["7", "9"]')

  source "$SERVICE_PATH/utils/telemetry_context"

  assert_equal "$SCOPE_ID" "7"
}

@test "telemetry_context: falls back to the scope when the arguments carry no ids" {
  CONTEXT=$(echo "$CONTEXT" | jq -c 'del(.arguments) | .scope.application_id = 4 | .scope.active_deployment = 12')

  source "$SERVICE_PATH/utils/telemetry_context"

  assert_equal "$SCOPE_ID" "7"
  assert_equal "$APPLICATION_ID" "4"
  assert_equal "$DEPLOYMENT_ID" "12"
}

@test "telemetry_context: a value with shell syntax is data, not code" {
  CONTEXT=$(echo "$CONTEXT" | jq -c '.tags.namespace = "$(touch '"$TEST_OUTPUT_DIR"'/injected)"')

  source "$SERVICE_PATH/utils/telemetry_context"

  assert_file_not_exists "$TEST_OUTPUT_DIR/injected"
}

@test "telemetry_iso_time: converts unix milliseconds and keeps ISO times" {
  source "$SERVICE_PATH/utils/telemetry_context"

  assert_equal "$(telemetry_iso_time 1769472000000)" "2026-01-27T00:00:00Z"
  assert_equal "$(telemetry_iso_time 2026-01-27T00:00:00Z)" "2026-01-27T00:00:00Z"
  assert_equal "$(telemetry_iso_time "")" ""
}

@test "azure_context: names the app like the deployment does" {
  load_context

  assert_equal "$APP_NAME" "tools-automation-development-tools-7"
}

@test "azure_context: the subscription and resource group come from the scope's own configuration" {
  load_context

  assert_equal "$AZURE_SUBSCRIPTION_ID" "test-subscription-id"
  assert_equal "$AZURE_RESOURCE_GROUP" "test-resource-group"
  assert_equal "$AZURE_RESOURCE_ID" "/subscriptions/test-subscription-id/resourceGroups/test-resource-group/providers/Microsoft.Web/sites/tools-automation-development-tools-7"
  assert_contains "$(cat "$NP_CALL_LOG")" "--categories scope-configurations --show-ascendants --dimensions environment:development"
}

@test "azure_context: another scope type's configuration at the same level is ignored" {
  export NP_SCOPE_CONFIGURATION_RESPONSE="$TEST_OUTPUT_DIR/config.json"
  echo '{"results":[{"nrn":"organization=1:account=2:namespace=3:application=4","specification_id":"spec-other","attributes":{"provider":{"azure_subscription_id":"wrong","azure_resource_group":"wrong"}}},{"nrn":"organization=1","specification_id":"spec-azure-apps","attributes":{"provider":{"azure_subscription_id":"ours","azure_resource_group":"ours-rg"}}}]}' > "$NP_SCOPE_CONFIGURATION_RESPONSE"

  load_context

  assert_equal "$AZURE_SUBSCRIPTION_ID" "ours"
  assert_equal "$AZURE_RESOURCE_GROUP" "ours-rg"
}

@test "azure_context: the subscription falls back to the cloud provider" {
  export NP_SCOPE_CONFIGURATION_RESPONSE="$TEST_OUTPUT_DIR/config.json"
  echo '{"results":[{"nrn":"organization=1","specification_id":"spec-azure-apps","attributes":{"provider":{"azure_resource_group":"apps-rg"}}}]}' > "$NP_SCOPE_CONFIGURATION_RESPONSE"

  load_context

  assert_equal "$AZURE_SUBSCRIPTION_ID" "test-subscription-id"
  assert_equal "$AZURE_RESOURCE_GROUP" "apps-rg"
}

@test "azure_context: fails when the resource group cannot be resolved" {
  export NP_SCOPE_CONFIGURATION_RESPONSE="$TEST_OUTPUT_DIR/config.json"
  echo '{"results":[]}' > "$NP_SCOPE_CONFIGURATION_RESPONSE"

  run bash -c 'source "$SERVICE_PATH/utils/telemetry_context"; source "$SERVICE_PATH/utils/azure_context"'

  assert_equal "$status" "1"
  assert_contains "$output" "Could not resolve the Azure subscription and resource group of scope 7"
}

@test "azure_context: fails without a scope id" {
  CONTEXT='{"scope":{"slug":"development-tools"},"tags":{"namespace":"tools","application":"automation"}}'

  run bash -c 'source "$SERVICE_PATH/utils/telemetry_context"; source "$SERVICE_PATH/utils/azure_context"'

  assert_equal "$status" "1"
  assert_contains "$output" "Missing required parameter: scope_id"
}

@test "azure_context: fails without slugs" {
  CONTEXT='{"arguments":{"scope_id":"7"}}'

  run bash -c 'source "$SERVICE_PATH/utils/telemetry_context"; source "$SERVICE_PATH/utils/azure_context"'

  assert_equal "$status" "1"
  assert_contains "$output" "Could not extract slugs from context"
}

@test "azure_context: service principal token, client and tenant from the cloud provider" {
  load_context

  assert_equal "$AZURE_ACCESS_TOKEN" "mock-azure-token"
  assert_contains "$(cat "$CURL_CALL_LOG")" "https://login.microsoftonline.com/test-tenant-id/oauth2/v2.0/token"
  assert_contains "$(cat "$CURL_CALL_LOG")" "client_id=test-client-id"
  assert_contains "$(cat "$CURL_CALL_LOG")" "client_secret=test-client-secret"
}

@test "azure_context: workload identity token uses the federated assertion" {
  unset ARM_CLIENT_SECRET
  export AZURE_CLIENT_ID="wi-client" AZURE_TENANT_ID="wi-tenant"
  export AZURE_FEDERATED_TOKEN_FILE="$TEST_OUTPUT_DIR/token"
  echo "federated-token" > "$AZURE_FEDERATED_TOKEN_FILE"

  load_context

  assert_equal "$AZURE_ACCESS_TOKEN" "mock-azure-token"
  assert_contains "$(cat "$CURL_CALL_LOG")" "client_assertion=federated-token"
  assert_contains "$(cat "$CURL_CALL_LOG")" "client_id=wi-client"
}

@test "azure_context: managed identity token comes from az" {
  unset ARM_CLIENT_SECRET
  export AZ_MOCK_RESPONSE="$TEST_OUTPUT_DIR/az_token.json"
  echo '{"accessToken":"msi-token"}' > "$AZ_MOCK_RESPONSE"

  load_context

  assert_equal "$AZURE_ACCESS_TOKEN" "msi-token"
  assert_contains "$(cat "$AZ_CALL_LOG")" "account get-access-token --resource https://management.azure.com/"
}

@test "azure_context: the token is cached between requests, owner-only" {
  load_context
  first_calls=$(grep -c "oauth2" "$CURL_CALL_LOG")

  unset AZURE_ACCESS_TOKEN AZURE_CLIENT_ID AZURE_TENANT_ID AZURE_CLIENT_SECRET
  load_context

  assert_equal "$first_calls" "1"
  assert_equal "$(grep -c "oauth2" "$CURL_CALL_LOG")" "1"
  assert_equal "$AZURE_ACCESS_TOKEN" "mock-azure-token"
  cache_file=$(find "$AZURE_TOKEN_CACHE_DIR" -type f)
  assert_equal "$(stat -f '%Lp' "$cache_file" 2>/dev/null || stat -c '%a' "$cache_file")" "600"
}

@test "azure_context: an expired cached token is requested again" {
  load_context
  cache_file=$(find "$AZURE_TOKEN_CACHE_DIR" -type f)
  echo '{"access_token":"stale-token","expires_at":1}' > "$cache_file"

  unset AZURE_ACCESS_TOKEN AZURE_CLIENT_ID AZURE_TENANT_ID AZURE_CLIENT_SECRET
  load_context

  assert_equal "$AZURE_ACCESS_TOKEN" "mock-azure-token"
  assert_equal "$(grep -c "oauth2" "$CURL_CALL_LOG")" "2"
}

@test "azure_context: fails when Azure gives no token" {
  unset ARM_CLIENT_SECRET

  run bash -c 'source "$SERVICE_PATH/utils/telemetry_context"; source "$SERVICE_PATH/utils/azure_context"'

  assert_equal "$status" "1"
  assert_contains "$output" "Failed to get an Azure access token"
}
