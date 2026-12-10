#!/usr/bin/env bats
# Unit tests for log/build_context

load ../../../deployment/tests/resources/telemetry_helper

setup() {
  telemetry_setup
  export CONTEXT=$(jq -c '.notification' "$PROJECT_DIR/tests/resources/log_action_context.json")
}
teardown() { telemetry_teardown; }

@test "log/build_context: reads the request" {
  source "$PROJECT_DIR/build_context"

  assert_equal "$SCOPE_ID" "7"
  assert_equal "$FILTER_PATTERN" "ERROR"
  assert_equal "$LIMIT" "100"
  assert_equal "$START_TIME" "2026-01-27T00:00:00Z"
  assert_empty "$END_TIME"
  assert_empty "$NEXT_PAGE_TOKEN"
}

@test "log/build_context: times in unix milliseconds become ISO without python" {
  CONTEXT=$(echo "$CONTEXT" | jq -c '.arguments.start_time = 1769472000000 | .arguments.end_time = "1769475600000"')

  source "$PROJECT_DIR/build_context"

  assert_equal "$START_TIME" "2026-01-27T00:00:00Z"
  assert_equal "$END_TIME" "2026-01-27T01:00:00Z"
}

@test "log/build_context: resolves the App Service and a token" {
  source "$PROJECT_DIR/build_context"

  assert_equal "$APP_NAME" "tools-automation-development-tools-7"
  assert_equal "$AZURE_ACCESS_TOKEN" "mock-azure-token"
}

@test "log/build_context: a filter with shell syntax is data, not code" {
  CONTEXT=$(echo "$CONTEXT" | jq -c '.arguments.filter_pattern = "$(touch '"$TEST_OUTPUT_DIR"'/injected)"')

  source "$PROJECT_DIR/build_context"

  assert_file_not_exists "$TEST_OUTPUT_DIR/injected"
  assert_contains "$FILTER_PATTERN" "touch"
}
