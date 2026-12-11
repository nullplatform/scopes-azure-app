#!/bin/bash
# Shared setup for the unit tests of deployment/scripts.
#
# Sets PROJECT_DIR (deployment), SERVICE_PATH (azure-apps), CONTEXT, puts the
# np/az/curl mocks first in PATH and gives each test its own call logs and
# output directory.

common_setup() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_DIR="$(cd "$TEST_DIR/../.." && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"
  SERVICE_PATH="$(cd "$PROJECT_DIR/.." && pwd)"
  MOCKS_DIR="$PROJECT_DIR/tests/resources/mocks"

  # shellcheck source=/dev/null
  source "$PROJECT_ROOT/testing/assertions.sh"

  TEST_OUTPUT_DIR=$(mktemp -d)
  export NP_OUTPUT_DIR="$TEST_OUTPUT_DIR"
  export NP_CALL_LOG="$TEST_OUTPUT_DIR/np_calls.log"
  export AZ_CALL_LOG="$TEST_OUTPUT_DIR/az_calls.log"
  export CURL_CALL_LOG="$TEST_OUTPUT_DIR/curl_calls.log"
  : > "$NP_CALL_LOG"
  : > "$AZ_CALL_LOG"
  : > "$CURL_CALL_LOG"

  export ORIGINAL_PATH="$PATH"
  export PATH="$MOCKS_DIR:$PATH"

  CONTEXT=$(cat "$PROJECT_DIR/tests/resources/context.json")
  export CONTEXT SERVICE_PATH PROJECT_DIR TEST_OUTPUT_DIR

  # A clean slate: none of the agent's variables may leak in from the host.
  unset AZURE_SUBSCRIPTION_ID AZURE_RESOURCE_GROUP AZURE_LOCATION AZURE_CLIENT_ID AZURE_CLIENT_SECRET \
    AZURE_TENANT_ID AZURE_FEDERATED_TOKEN_FILE ARM_SUBSCRIPTION_ID ARM_CLIENT_ID ARM_CLIENT_SECRET \
    ARM_TENANT_ID ARM_USE_MSI ARM_USE_OIDC ARM_OIDC_TOKEN_FILE ARM_ACCESS_KEY \
    TOFU_PROVIDER_STORAGE_ACCOUNT TOFU_PROVIDER_CONTAINER TOFU_PROVIDER_RESOURCE_GROUP TOFU_PROVIDER_STATE_AUTH \
    TOFU_VARIABLES TOFU_INIT_VARIABLES TOFU_ACTION TOFU_OUTPUTS IMAGE_SOURCE ENABLE_STAGING_SLOT \
    PRESERVE_PRODUCTION_IMAGE HEALTH_TARGET STAGING_TRAFFIC_PERCENT NETWORK_LAYER CUSTOM_DOMAIN \
    DOCKER_REGISTRY_USERNAME DOCKER_REGISTRY_PASSWORD CONTAINER_PORT ENABLE_APPLICATION_IDENTITY \
    AZ_IDENTITY NP_SCOPE_LIST_RESPONSE NP_LINK_LIST_RESPONSE NP_SCOPE_LIST_EXIT_CODE NP_LINK_LIST_EXIT_CODE 2>/dev/null || true
}

common_teardown() {
  export PATH="$ORIGINAL_PATH"
  [ -d "${TEST_OUTPUT_DIR:-}" ] && rm -rf "$TEST_OUTPUT_DIR"
  return 0
}

# Puts a scope configuration in CONTEXT, as build_context does after resolving it.
set_scope_configuration() {
  CONTEXT=$(echo "$CONTEXT" | jq -c --argjson configuration "$1" '.providers["scope-configurations"] = $configuration')
  export CONTEXT
}

tofu_variable() {
  echo "$TOFU_VARIABLES" | jq -r "$1"
}
