#!/usr/bin/env bats
# Unit tests for deployment/scripts/azure_setup

load ../resources/test_helper

CONFIGURATION='{"provider":{"azure_subscription_id":"sub-123","azure_resource_group":"apps-rg","azure_state_storage_account":"statesa","azure_state_container":"tfstate"}}'

setup() {
  common_setup
  set_scope_configuration "$CONFIGURATION"
  export STATE_KEY="nullplatform/scopes/azure-apps/tools/automation/development-tools-7"
  export TOFU_VARIABLES='{"app_name":"my-app"}'
}
teardown() { common_teardown; }

run_azure_setup() {
  source "$PROJECT_DIR/scripts/azure_setup" >/dev/null
}

@test "azure_setup: reads the provider from the scope configuration" {
  run_azure_setup

  assert_equal "$AZURE_SUBSCRIPTION_ID" "sub-123"
  assert_equal "$AZURE_RESOURCE_GROUP" "apps-rg"
  assert_equal "$(tofu_variable .resource_group_name)" "apps-rg"
  assert_equal "$(tofu_variable .backend_storage_account_name)" "statesa"
  assert_equal "$(tofu_variable .backend_container_name)" "tfstate"
  assert_equal "$(tofu_variable .app_name)" "my-app"
}

@test "azure_setup: the subscription falls back to the cloud provider, then the environment" {
  set_scope_configuration '{"provider":{"azure_resource_group":"apps-rg","azure_state_storage_account":"statesa","azure_state_container":"tfstate"}}'
  run_azure_setup
  assert_equal "$AZURE_SUBSCRIPTION_ID" "test-subscription-id"

  CONTEXT=$(echo "$CONTEXT" | jq 'del(.providers["cloud-providers"])')
  export AZURE_SUBSCRIPTION_ID="env-subscription"
  run_azure_setup
  assert_equal "$AZURE_SUBSCRIPTION_ID" "env-subscription"
}

@test "azure_setup: fails listing every missing field" {
  set_scope_configuration '{}'
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.providers["cloud-providers"])')

  run bash -c 'source "$PROJECT_DIR/scripts/azure_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "❌ azure_subscription_id is missing"
  assert_contains "$output" "• provider.azure_resource_group"
  assert_contains "$output" "• provider.azure_state_storage_account"
  assert_contains "$output" "• provider.azure_state_container"
}

@test "azure_setup: the environment covers an installation without scope configuration" {
  set_scope_configuration '{}'
  export AZURE_RESOURCE_GROUP="env-rg" TOFU_PROVIDER_STORAGE_ACCOUNT="envsa" TOFU_PROVIDER_CONTAINER="envcontainer"

  run_azure_setup

  assert_equal "$AZURE_RESOURCE_GROUP" "env-rg"
  assert_equal "$(tofu_variable .backend_storage_account_name)" "envsa"
}

@test "azure_setup: the location defaults to the resource group's" {
  export AZ_GROUP_LOCATION="westus3"

  run_azure_setup

  assert_equal "$AZURE_LOCATION" "westus3"
  assert_equal "$(tofu_variable .location)" "westus3"
  assert_contains "$(cat "$AZ_CALL_LOG")" "group show --name apps-rg"
}

@test "azure_setup: an explicit location is not looked up" {
  set_scope_configuration "$(echo "$CONFIGURATION" | jq '.provider.azure_location = "brazilsouth"')"

  run_azure_setup

  assert_equal "$AZURE_LOCATION" "brazilsouth"
  [[ "$(cat "$AZ_CALL_LOG")" != *"group show"* ]]
}

@test "azure_setup: fails when the resource group cannot be read" {
  export AZ_GROUP_LOCATION=""

  run bash -c 'source "$PROJECT_DIR/scripts/azure_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "Could not read the location of resource group 'apps-rg'"
  assert_contains "$output" "ResourceGroupNotFound"
}

@test "azure_setup: the state lives in the scope's resource group unless configured" {
  run_azure_setup
  assert_contains "$TOFU_INIT_VARIABLES" "-backend-config=resource_group_name=apps-rg"

  unset TOFU_INIT_VARIABLES
  set_scope_configuration "$(echo "$CONFIGURATION" | jq '.provider.azure_state_resource_group = "state-rg"')"
  run_azure_setup
  assert_contains "$TOFU_INIT_VARIABLES" "-backend-config=resource_group_name=state-rg"
  assert_equal "$(tofu_variable .backend_resource_group_name)" "state-rg"
}

@test "azure_setup: builds the backend configuration with the scope's state key" {
  run_azure_setup

  assert_contains "$TOFU_INIT_VARIABLES" "-backend-config=storage_account_name=statesa"
  assert_contains "$TOFU_INIT_VARIABLES" "-backend-config=container_name=tfstate"
  assert_contains "$TOFU_INIT_VARIABLES" "-backend-config=key=$STATE_KEY"
}

@test "azure_setup: the state is read with the agent identity by default" {
  run_azure_setup

  assert_contains "$TOFU_INIT_VARIABLES" "-backend-config=use_azuread_auth=true"
  assert_equal "$(tofu_variable .backend_use_azuread_auth)" "true"
}

@test "azure_setup: key authentication drops use_azuread_auth" {
  set_scope_configuration "$(echo "$CONFIGURATION" | jq '.provider.azure_state_auth = "key"')"

  run_azure_setup

  [[ "$TOFU_INIT_VARIABLES" != *"use_azuread_auth"* ]]
  assert_equal "$(tofu_variable .backend_use_azuread_auth)" "false"
}

@test "azure_setup: rejects an unknown state authentication" {
  set_scope_configuration "$(echo "$CONFIGURATION" | jq '.provider.azure_state_auth = "sas"')"

  run bash -c 'source "$PROJECT_DIR/scripts/azure_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "azure_state_auth must be 'azuread' or 'key', got 'sas'"
}

@test "azure_setup: reuses an existing az session" {
  run bash -c 'source "$PROJECT_DIR/scripts/azure_setup"'

  assert_equal "$status" "0"
  assert_contains "$output" "az_login=existing session"
  [[ "$(cat "$AZ_CALL_LOG")" != *"login"* ]]
  assert_contains "$(cat "$AZ_CALL_LOG")" "account set --subscription sub-123"
}

@test "azure_setup: logs in with a service principal and hands it to OpenTofu" {
  export AZ_ACCOUNT_SHOW_EXIT_CODE=1
  export AZURE_CLIENT_ID="client" AZURE_CLIENT_SECRET="secret" AZURE_TENANT_ID="tenant"

  run_azure_setup

  assert_contains "$(cat "$AZ_CALL_LOG")" "login --service-principal --username client --password secret --tenant tenant"
  assert_equal "$ARM_CLIENT_ID" "client"
  assert_equal "$ARM_CLIENT_SECRET" "secret"
  assert_equal "$ARM_TENANT_ID" "tenant"
  assert_equal "$ARM_SUBSCRIPTION_ID" "sub-123"
  assert_empty "${ARM_USE_MSI:-}"
}

@test "azure_setup: accepts the ARM_* names and the cloud provider's client and tenant" {
  export AZ_ACCOUNT_SHOW_EXIT_CODE=1
  export ARM_CLIENT_SECRET="arm-secret"

  run_azure_setup

  assert_contains "$(cat "$AZ_CALL_LOG")" "login --service-principal --username test-client-id --password arm-secret --tenant test-tenant-id"
}

@test "azure_setup: logs in with workload identity" {
  export AZ_ACCOUNT_SHOW_EXIT_CODE=1
  export AZURE_CLIENT_ID="client" AZURE_TENANT_ID="tenant"
  export AZURE_FEDERATED_TOKEN_FILE="$TEST_OUTPUT_DIR/token"
  echo "federated-token" > "$AZURE_FEDERATED_TOKEN_FILE"

  run_azure_setup

  assert_contains "$(cat "$AZ_CALL_LOG")" "login --service-principal --username client --tenant tenant --federated-token federated-token"
  assert_equal "$ARM_USE_OIDC" "true"
  assert_equal "$ARM_OIDC_TOKEN_FILE" "$AZURE_FEDERATED_TOKEN_FILE"
}

@test "azure_setup: falls back to the managed identity" {
  export AZ_ACCOUNT_SHOW_EXIT_CODE=1
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.providers["cloud-providers"].authentication.client_id, .providers["cloud-providers"].authentication.tenant_id)')

  run_azure_setup

  assert_contains "$(cat "$AZ_CALL_LOG")" "login --identity"
  assert_equal "$ARM_USE_MSI" "true"
}

@test "azure_setup: a failed login explains the identity layouts" {
  export AZ_ACCOUNT_SHOW_EXIT_CODE=1 AZ_FAIL_ON="login" AZ_FAIL_MESSAGE="AADSTS7000215: Invalid client secret"
  export AZURE_CLIENT_ID="client" AZURE_CLIENT_SECRET="bad" AZURE_TENANT_ID="tenant"

  run bash -c 'source "$PROJECT_DIR/scripts/azure_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "❌ az login failed"
  assert_contains "$output" "AZURE_CLIENT_ID + AZURE_CLIENT_SECRET + AZURE_TENANT_ID"
  assert_contains "$output" "AADSTS7000215"
}
