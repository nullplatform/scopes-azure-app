#!/usr/bin/env bats
# Unit tests for instance/build_context

load ../../../deployment/tests/resources/telemetry_helper

setup() {
  telemetry_setup
  export CONTEXT=$(cat "$PROJECT_DIR/tests/resources/instance_context.json")
}
teardown() { telemetry_teardown; }

@test "instance/build_context: resolves the scope and its App Service" {
  source "$PROJECT_DIR/build_context"

  assert_equal "$SCOPE_ID" "7"
  assert_equal "$APPLICATION_ID" "4"
  assert_equal "$DEPLOYMENT_ID" "8"
  assert_equal "$APP_NAME" "tools-automation-development-tools-7"
  assert_equal "$AZURE_ACCESS_TOKEN" "mock-azure-token"
  assert_contains "$AZURE_RESOURCE_ID" "/resourceGroups/test-resource-group/providers/Microsoft.Web/sites/tools-automation-development-tools-7"
}

@test "instance/build_context: lists ten instances unless told otherwise" {
  source "$PROJECT_DIR/build_context"
  assert_equal "$LIMIT" "10"

  LIMIT=3
  source "$PROJECT_DIR/build_context"
  assert_equal "$LIMIT" "3"
}

@test "instance/build_context: never uses az or tofu with a service principal" {
  source "$PROJECT_DIR/build_context"

  assert_equal "$(wc -l < "$AZ_CALL_LOG" | tr -d ' ')" "0"
}
