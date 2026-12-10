#!/usr/bin/env bats
# Unit tests for metric/build_context

load ../../../deployment/tests/resources/telemetry_helper

setup() {
  telemetry_setup
  export CONTEXT=$(cat "$PROJECT_DIR/tests/resources/metric_context.json")
}
teardown() { telemetry_teardown; }

@test "metric/build_context: reads the request" {
  source "$PROJECT_DIR/build_context"

  assert_equal "$SCOPE_ID" "7"
  assert_equal "$METRIC_NAME" "system.cpu_usage_percentage"
  assert_equal "$START_TIME" "2026-01-27T00:00:00Z"
  assert_equal "$END_TIME" "2026-01-27T01:00:00Z"
  assert_equal "$INTERVAL" "5"
}

@test "metric/build_context: times in unix milliseconds become ISO" {
  CONTEXT=$(echo "$CONTEXT" | jq -c '.arguments.start_time = 1769472000000 | .arguments.end_time = 1769475600000')

  source "$PROJECT_DIR/build_context"

  assert_equal "$START_TIME" "2026-01-27T00:00:00Z"
  assert_equal "$END_TIME" "2026-01-27T01:00:00Z"
}

@test "metric/build_context: the interval defaults to five minutes" {
  CONTEXT=$(echo "$CONTEXT" | jq -c 'del(.arguments.interval)')

  source "$PROJECT_DIR/build_context"

  assert_equal "$INTERVAL" "5"
}

@test "metric/build_context: resolves the App Service and a token" {
  source "$PROJECT_DIR/build_context"

  assert_equal "$AZURE_ACCESS_TOKEN" "mock-azure-token"
  assert_equal "$AZURE_RESOURCE_ID" "/subscriptions/test-subscription-id/resourceGroups/test-resource-group/providers/Microsoft.Web/sites/tools-automation-development-tools-7"
}
