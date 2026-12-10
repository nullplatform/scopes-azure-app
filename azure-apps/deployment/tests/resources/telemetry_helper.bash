#!/bin/bash
# Shared setup for the unit tests of instance/, log/, metric/ and utils/.
#
# Puts the np/az/curl mocks first in PATH, gives each test its own call logs
# and token cache, and sets the agent's service principal.

telemetry_setup() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_DIR="$(cd "$TEST_DIR/../.." && pwd)"
  AZURE_APPS_DIR="$(cd "$PROJECT_DIR/.." && pwd)"
  PROJECT_ROOT="$(cd "$AZURE_APPS_DIR/.." && pwd)"
  MOCKS_DIR="$AZURE_APPS_DIR/deployment/tests/resources/mocks"
  RESPONSES_DIR="$MOCKS_DIR/responses"

  # shellcheck source=/dev/null
  source "$PROJECT_ROOT/testing/assertions.sh"

  TEST_OUTPUT_DIR=$(mktemp -d)
  export NP_CALL_LOG="$TEST_OUTPUT_DIR/np_calls.log"
  export AZ_CALL_LOG="$TEST_OUTPUT_DIR/az_calls.log"
  export CURL_CALL_LOG="$TEST_OUTPUT_DIR/curl_calls.log"
  : > "$NP_CALL_LOG"
  : > "$AZ_CALL_LOG"
  : > "$CURL_CALL_LOG"
  export AZURE_TOKEN_CACHE_DIR="$TEST_OUTPUT_DIR/token-cache"

  export ORIGINAL_PATH="$PATH"
  export PATH="$MOCKS_DIR:$PATH"
  export SERVICE_PATH="$AZURE_APPS_DIR"
  export NP_PROVIDER_RESPONSE="$RESPONSES_DIR/np_provider_list.json"

  unset AZURE_SUBSCRIPTION_ID AZURE_RESOURCE_GROUP AZURE_CLIENT_ID AZURE_CLIENT_SECRET AZURE_TENANT_ID \
    AZURE_FEDERATED_TOKEN_FILE ARM_SUBSCRIPTION_ID ARM_CLIENT_ID ARM_TENANT_ID ARM_CLIENT_SECRET \
    AZURE_ACCESS_TOKEN SCOPE_CONFIGURATION_SLUG 2>/dev/null || true

  # The secret lives on the agent; client and tenant come from the cloud provider.
  export ARM_CLIENT_SECRET="test-client-secret"
}

telemetry_teardown() {
  export PATH="$ORIGINAL_PATH"
  [ -d "${TEST_OUTPUT_DIR:-}" ] && rm -rf "$TEST_OUTPUT_DIR"
  return 0
}

# What a telemetry build_context leaves for its script.
set_telemetry_environment() {
  export APP_NAME="tools-automation-development-tools-7"
  export SCOPE_ID="7" APPLICATION_ID="4" DEPLOYMENT_ID="8"
  export AZURE_SUBSCRIPTION_ID="test-subscription-id" AZURE_RESOURCE_GROUP="test-resource-group"
  export AZURE_ACCESS_TOKEN="mock-azure-token"
  export AZURE_RESOURCE_ID="/subscriptions/test-subscription-id/resourceGroups/test-resource-group/providers/Microsoft.Web/sites/$APP_NAME"
}
