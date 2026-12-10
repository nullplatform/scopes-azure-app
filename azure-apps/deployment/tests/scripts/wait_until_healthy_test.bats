#!/usr/bin/env bats
# Unit tests for deployment/scripts/wait_until_healthy

load ../resources/test_helper

setup() {
  common_setup

  # A curl that answers the status codes of CURL_STATUSES in order, repeating
  # the last one, and a sleep that does not wait.
  BIN_DIR="$TEST_OUTPUT_DIR/bin"
  mkdir -p "$BIN_DIR"
  cat > "$BIN_DIR/curl" <<'MOCK'
#!/bin/bash
echo "$*" >> "$CURL_CALL_LOG"
count=$(wc -l < "$CURL_CALL_LOG" | tr -d ' ')
read -ra statuses <<< "$CURL_STATUSES"
index=$((count - 1))
[ "$index" -lt "${#statuses[@]}" ] || index=$((${#statuses[@]} - 1))
printf '%s' "${statuses[$index]}"
MOCK
  printf '#!/bin/bash\nexit 0\n' > "$BIN_DIR/sleep"
  chmod +x "$BIN_DIR/curl" "$BIN_DIR/sleep"
  export PATH="$BIN_DIR:$PATH"

  export TOFU_OUTPUTS='{"app_service_default_hostname":"my-app.azurewebsites.net","staging_slot_hostname":"my-app-staging.azurewebsites.net"}'
  export HEALTH_CHECK_PATH="/healthz"
  export CURL_STATUSES="200"
}
teardown() { common_teardown; }

run_wait() {
  run bash -c 'source "$PROJECT_DIR/scripts/wait_until_healthy"; echo "workflow continues"'
}

@test "wait_until_healthy: production answers on the health check path" {
  run_wait

  assert_equal "$status" "0"
  assert_contains "$output" "production answered HTTP 200"
  assert_contains "$(cat "$CURL_CALL_LOG")" "https://my-app.azurewebsites.net/healthz"
}

@test "wait_until_healthy: a blue-green deployment waits for the staging slot" {
  export HEALTH_TARGET=staging

  run_wait

  assert_equal "$status" "0"
  assert_contains "$(cat "$CURL_CALL_LOG")" "https://my-app-staging.azurewebsites.net/healthz"
}

@test "wait_until_healthy: keeps asking while the container starts" {
  export CURL_STATUSES="000 503 404 200"

  run_wait

  assert_equal "$status" "0"
  assert_equal "$(wc -l < "$CURL_CALL_LOG" | tr -d ' ')" "4"
}

@test "wait_until_healthy: with a health check path, 404 is not healthy" {
  export CURL_STATUSES="404" WAIT_FOR_HEALTH=true
  set_scope_configuration '{"deployment":{"health_timeout_seconds":10}}'

  run_wait

  assert_equal "$status" "1"
  assert_contains "$output" "did not become healthy within 10s (last answer: HTTP 404)"
  assert_contains "$output" "runtime.container_port"
}

@test "wait_until_healthy: without a health check path, any answer below 500 on / counts" {
  export HEALTH_CHECK_PATH="" CURL_STATUSES="404"

  run_wait

  assert_equal "$status" "0"
  assert_contains "$(cat "$CURL_CALL_LOG")" "https://my-app.azurewebsites.net/"
}

@test "wait_until_healthy: without a health check path, 503 is still not healthy" {
  export HEALTH_CHECK_PATH="" CURL_STATUSES="503"
  set_scope_configuration '{"deployment":{"health_timeout_seconds":10}}'

  run_wait

  assert_equal "$status" "1"
}

@test "wait_until_healthy: 401 and 403 mean the app answered behind access restrictions" {
  for code in 401 403; do
    : > "$CURL_CALL_LOG"
    CURL_STATUSES="$code" run_wait
    assert_equal "$status" "0"
    assert_contains "$output" "answered HTTP $code"
  done
}

@test "wait_until_healthy: skipped when the action deploys no release" {
  for setting in "HEALTH_TARGET=none" "IMAGE_SOURCE=placeholder" "TOFU_ACTION=skip" "TOFU_ACTION=destroy"; do
    : > "$CURL_CALL_LOG"
    run env "$setting" bash -c 'source "$PROJECT_DIR/scripts/wait_until_healthy"; echo "workflow continues"'
    assert_equal "$status" "0"
    assert_contains "$output" "Not waiting for the app"
    assert_contains "$output" "workflow continues"
    assert_equal "$(wc -l < "$CURL_CALL_LOG" | tr -d ' ')" "0"
  done
}

@test "wait_until_healthy: the scope configuration turns the wait off" {
  set_scope_configuration '{"deployment":{"wait_for_health":false}}'

  run_wait

  assert_equal "$status" "0"
  assert_contains "$output" "deployment.wait_for_health is off"
  assert_equal "$(wc -l < "$CURL_CALL_LOG" | tr -d ' ')" "0"
}

@test "wait_until_healthy: rejects an unknown target" {
  export HEALTH_TARGET=canary

  run_wait

  assert_equal "$status" "1"
  assert_contains "$output" "Unknown HEALTH_TARGET 'canary'"
}

@test "wait_until_healthy: a health check path that is not a path is rejected before any request" {
  for path in "@evil.example.com/" "healthz" "/a b" "/x#@evil"; do
    : > "$CURL_CALL_LOG"
    HEALTH_CHECK_PATH="$path" run_wait
    assert_equal "$status" "1"
    assert_contains "$output" "Invalid health check path"
    assert_equal "$(wc -l < "$CURL_CALL_LOG" | tr -d ' ')" "0"
  done
}

@test "wait_until_healthy: a path with a query string is accepted" {
  HEALTH_CHECK_PATH="/health?probe=ready&v=1" run_wait

  assert_equal "$status" "0"
  assert_contains "$(cat "$CURL_CALL_LOG")" "https://my-app.azurewebsites.net/health?probe=ready&v=1"
}
