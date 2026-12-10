#!/usr/bin/env bats
# Unit tests for deployment/scripts/publish_scope_domain

load ../resources/test_helper

setup() {
  common_setup
  export TOFU_OUTPUTS='{"app_service_default_hostname":"my-app-abc123.eastus2-01.azurewebsites.net"}'
}
teardown() { common_teardown; }

@test "publish_scope_domain: sets the hostname App Service assigned" {
  run bash -c 'source "$PROJECT_DIR/scripts/publish_scope_domain"'

  assert_equal "$status" "0"
  assert_contains "$(cat "$NP_CALL_LOG")" 'scope patch --id 7 --body {"domain":"my-app-abc123.eastus2-01.azurewebsites.net"}'
  assert_contains "$output" "Scope domain set successfully"
}

@test "publish_scope_domain: the custom domain wins" {
  export CUSTOM_DOMAIN="automation-development-tools.apps.example.com"

  run bash -c 'source "$PROJECT_DIR/scripts/publish_scope_domain"'

  assert_equal "$status" "0"
  assert_contains "$(cat "$NP_CALL_LOG")" '{"domain":"automation-development-tools.apps.example.com"}'
}

@test "publish_scope_domain: does not patch a domain that is already set" {
  CONTEXT=$(echo "$CONTEXT" | jq '.scope.domain = "my-app-abc123.eastus2-01.azurewebsites.net"')

  run bash -c 'source "$PROJECT_DIR/scripts/publish_scope_domain"'

  assert_equal "$status" "0"
  assert_contains "$output" "already set"
  assert_equal "$(wc -l < "$NP_CALL_LOG" | tr -d ' ')" "0"
}

@test "publish_scope_domain: does nothing on destroy or skip" {
  for action in destroy skip; do
    : > "$NP_CALL_LOG"
    TOFU_ACTION="$action" run bash -c 'source "$PROJECT_DIR/scripts/publish_scope_domain"; echo "workflow continues"'
    assert_equal "$status" "0"
    assert_contains "$output" "workflow continues"
    assert_equal "$(wc -l < "$NP_CALL_LOG" | tr -d ' ')" "0"
  done
}

@test "publish_scope_domain: a failed patch warns and does not fail the action" {
  export NP_MOCK_EXIT_CODE=1

  run bash -c 'source "$PROJECT_DIR/scripts/publish_scope_domain"; echo "workflow continues"'

  assert_equal "$status" "0"
  assert_contains "$output" "Could not set the scope domain"
  assert_contains "$output" "workflow continues"
}

@test "publish_scope_domain: an API error with exit 0 is still reported" {
  export NP_SCOPE_PATCH_RESPONSE='{"error":"forbidden"}'

  run bash -c 'source "$PROJECT_DIR/scripts/publish_scope_domain"'

  assert_equal "$status" "0"
  assert_contains "$output" "Could not set the scope domain"
  assert_contains "$output" "forbidden"
}

@test "publish_scope_domain: without a hostname it warns and continues" {
  export TOFU_OUTPUTS='{}'

  run bash -c 'source "$PROJECT_DIR/scripts/publish_scope_domain"; echo "workflow continues"'

  assert_equal "$status" "0"
  assert_contains "$output" "the apply reported no hostname"
  assert_contains "$output" "workflow continues"
}
