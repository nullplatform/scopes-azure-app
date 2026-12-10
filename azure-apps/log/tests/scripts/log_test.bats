#!/usr/bin/env bats
# Unit tests for log/log

load ../../../deployment/tests/resources/telemetry_helper

setup() {
  telemetry_setup
  set_telemetry_environment
  export FILTER_PATTERN="" INSTANCE_ID="" LIMIT="" START_TIME="" END_TIME="" NEXT_PAGE_TOKEN=""
}
teardown() { telemetry_teardown; }

@test "log/log: returns the container log lines in order" {
  run bash "$PROJECT_DIR/log"

  assert_equal "$status" "0"
  assert_equal "$(echo "$output" | jq '.results | length')" "6"
  assert_equal "$(echo "$output" | jq -r '.results[0].datetime')" "2026-01-27T10:00:00Z"
  assert_contains "$(echo "$output" | jq -r '.results[0].message')" "Starting container"
  assert_equal "$(echo "$output" | jq -r '.next_page_token')" ""
}

@test "log/log: reads the Kudu host from Azure and uses the management token" {
  run bash "$PROJECT_DIR/log"

  calls=$(cat "$CURL_CALL_LOG")
  assert_contains "$calls" "-H Authorization: Bearer mock-azure-token https://test-app-abc123.scm.eastus2-01.azurewebsites.net/api/logs/docker"
  [[ "$calls" != *"publishingcredentials"* ]]
}

@test "log/log: falls back to the publishing credentials when Kudu refuses the token" {
  export CURL_KUDU_BEARER=rejected

  run bash "$PROJECT_DIR/log"

  assert_equal "$status" "0"
  assert_equal "$(echo "$output" | jq '.results | length')" "6"
  calls=$(cat "$CURL_CALL_LOG")
  assert_contains "$calls" "config/publishingcredentials/list"
  assert_contains "$calls" '-u $mock-user:mock-password https://test-app-abc123.scm.eastus2-01.azurewebsites.net/api/logs/docker'
}

@test "log/log: the publishing credentials never reach the disk" {
  export CURL_KUDU_BEARER=rejected TMPDIR="$TEST_OUTPUT_DIR/tmp"
  mkdir -p "$TMPDIR"

  run bash "$PROJECT_DIR/log"

  assert_equal "$status" "0"
  assert_empty "$(grep -rl "mock-password" "$TMPDIR" 2>/dev/null || true)"
  assert_empty "$(ls -A "$TMPDIR")"
}

@test "log/log: filters by pattern" {
  export FILTER_PATTERN="ERROR"

  run bash "$PROJECT_DIR/log"

  assert_equal "$(echo "$output" | jq '.results | length')" "1"
  assert_contains "$(echo "$output" | jq -r '.results[0].message')" "Connection refused to database"
}

@test "log/log: filters by time range" {
  export START_TIME="2026-01-27T10:00:05Z" END_TIME="2026-01-27T10:00:15Z"

  run bash "$PROJECT_DIR/log"

  assert_equal "$(echo "$output" | jq '.results | length')" "3"
}

@test "log/log: paginates with a token" {
  export LIMIT=4

  run bash "$PROJECT_DIR/log"
  assert_equal "$(echo "$output" | jq '.results | length')" "4"
  token=$(echo "$output" | jq -r '.next_page_token')
  assert_not_empty "$token"

  NEXT_PAGE_TOKEN="$token" run bash "$PROJECT_DIR/log"
  assert_equal "$(echo "$output" | jq '.results | length')" "2"
  assert_equal "$(echo "$output" | jq -r '.next_page_token')" ""
}

@test "log/log: during a blue-green deployment the staging slot's logs are included" {
  export CURL_STAGING_SLOT=true

  run bash "$PROJECT_DIR/log"

  assert_equal "$status" "0"
  assert_equal "$(echo "$output" | jq '.results | length')" "7"
  assert_contains "$(echo "$output" | jq -r '.results[-1].message')" "staging container started"
}

@test "log/log: no log files is an empty page" {
  export CURL_KUDU_LOG_LIST="[]"

  run bash "$PROJECT_DIR/log"

  assert_equal "$status" "0"
  assert_equal "$(echo "$output" | jq -c '.')" '{"results":[],"next_page_token":""}'
}
