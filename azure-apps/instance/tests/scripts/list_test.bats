#!/usr/bin/env bats
# Unit tests for instance/list

load ../../../deployment/tests/resources/telemetry_helper

setup() {
  telemetry_setup
  set_telemetry_environment
  export LIMIT=10
}
teardown() { telemetry_teardown; }

@test "instance/list: lists the production instances" {
  run bash "$PROJECT_DIR/list"

  assert_equal "$status" "0"
  assert_equal "$(echo "$output" | jq '.results | length')" "2"
  assert_equal "$(echo "$output" | jq -r '.results[0].id')" "instance1"
  assert_equal "$(echo "$output" | jq -r '.results[0].state')" "Running"
  assert_equal "$(echo "$output" | jq -r '.results[0].launch_time')" "2026-01-28T10:00:00Z"
}

@test "instance/list: the selector identifies scope, application, deployment and slot" {
  run bash "$PROJECT_DIR/list"

  assert_equal "$(echo "$output" | jq -c '.results[0].selector')" '{"scope_id":"7","application_id":"4","deployment_id":"8","slot":"production"}'
}

@test "instance/list: dns is the hostname Azure assigned, not one derived from the name" {
  run bash "$PROJECT_DIR/list"

  assert_equal "$(echo "$output" | jq -r '.results[0].details.dns')" "test-app-abc123.eastus2-01.azurewebsites.net"
  assert_equal "$(echo "$output" | jq -r '.results[0].details.namespace')" "test-resource-group"
}

@test "instance/list: queries production and the staging slot with the token" {
  run bash "$PROJECT_DIR/list"

  calls=$(cat "$CURL_CALL_LOG")
  assert_contains "$calls" "https://management.azure.com${AZURE_RESOURCE_ID}/instances?api-version="
  assert_contains "$calls" "https://management.azure.com${AZURE_RESOURCE_ID}/slots/staging/instances?api-version="
  assert_contains "$calls" "Authorization: Bearer mock-azure-token"
}

@test "instance/list: during a blue-green deployment the staging instances are listed too" {
  export CURL_STAGING_SLOT=true
  export CURL_MOCK_RESPONSE="$TEST_OUTPUT_DIR/instances.json"
  echo '{"value":[{"name":"blue","properties":{"state":"READY"}}]}' > "$CURL_MOCK_RESPONSE"

  run bash "$PROJECT_DIR/list"

  assert_equal "$status" "0"
  assert_equal "$(echo "$output" | jq -c '[.results[].selector.slot]')" '["production","staging"]'
  assert_equal "$(echo "$output" | jq -r '.results[1].details.dns')" "test-app-staging-abc123.eastus2-01.azurewebsites.net"
  assert_equal "$(echo "$output" | jq -r '.results[0].state')" "Running"
}

@test "instance/list: honours the limit" {
  export LIMIT=1

  run bash "$PROJECT_DIR/list"

  assert_equal "$(echo "$output" | jq '.results | length')" "1"
}

@test "instance/list: an app that does not exist yet has no instances" {
  export CURL_MOCK_RESPONSE="$TEST_OUTPUT_DIR/instances.json"
  echo '{"error":{"code":"ResourceNotFound"}}' > "$CURL_MOCK_RESPONSE"

  run bash "$PROJECT_DIR/list"

  assert_equal "$status" "0"
  assert_equal "$(echo "$output" | jq -c '.results')" "[]"
}
