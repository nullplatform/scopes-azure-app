#!/usr/bin/env bats
# Unit tests for deployment/scripts/application_identity_cleanup

load ../resources/test_helper

setup() {
  common_setup
  export AZURE_RESOURCE_GROUP="apps-rg"
  export AZ_IDENTITY='{"id":"/subscriptions/sub-1/resourceGroups/apps-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/np-4-development","clientId":"33333333-3333-3333-3333-333333333333","tags":{"application_id":"4","environment":"development"}}'
}
teardown() { common_teardown; }

run_cleanup() {
  run bash -c 'source "$PROJECT_DIR/scripts/application_identity_cleanup"'
  assert_equal "$status" "0"
}

deleted() {
  grep -c '^identity delete' "$AZ_CALL_LOG" || true
}

@test "application_identity_cleanup: removes the identity with the last scope and no links" {
  export NP_SCOPE_LIST_RESPONSE='{"results":[{"id":7,"status":"deleting","dimensions":{"environment":"development"}}]}'

  run_cleanup

  assert_equal "$(deleted)" "1"
  assert_contains "$(grep '^identity delete' "$AZ_CALL_LOG")" "--name np-4-development"
  assert_contains "$(grep '^scope list' "$NP_CALL_LOG")" "--application-id 4"
  assert_contains "$(grep '^link list' "$NP_CALL_LOG")" "--nrn organization=1:account=2:namespace=3:application=4"
}

@test "application_identity_cleanup: another scope of the environment keeps it" {
  export NP_SCOPE_LIST_RESPONSE='{"results":[{"id":7,"status":"deleting","dimensions":{"environment":"development"}},{"id":9,"status":"active","dimensions":{"environment":"Development"}}]}'

  run_cleanup

  assert_equal "$(deleted)" "0"
  assert_contains "$output" "1 other scope(s)"
}

@test "application_identity_cleanup: scopes of other environments, deleted or being deleted do not count" {
  export NP_SCOPE_LIST_RESPONSE='{"results":[{"id":9,"status":"active","dimensions":{"environment":"production"}},{"id":10,"status":"deleted","dimensions":{"environment":"development"}},{"id":11,"status":"deleting","dimensions":{"environment":"development"}},{"id":12,"status":"active","dimensions":{}}]}'

  run_cleanup

  assert_equal "$(deleted)" "1"
}

@test "application_identity_cleanup: a failed scope of the environment still keeps it" {
  export NP_SCOPE_LIST_RESPONSE='{"results":[{"id":9,"status":"failed","dimensions":{"environment":"development"}}]}'

  run_cleanup

  assert_equal "$(deleted)" "0"
}

@test "application_identity_cleanup: a service link of the application keeps it" {
  export NP_LINK_LIST_RESPONSE='{"results":[{"id":"link-1","status":"active","dimensions":{}}]}'

  run_cleanup

  assert_equal "$(deleted)" "0"
  assert_contains "$output" "1 service link(s)"
}

@test "application_identity_cleanup: a link of the same environment keeps it, one of another does not" {
  export NP_LINK_LIST_RESPONSE='{"results":[{"id":"link-1","status":"active","dimensions":{"environment":"production"}}]}'
  run_cleanup
  assert_equal "$(deleted)" "1"

  : > "$AZ_CALL_LOG"
  export NP_LINK_LIST_RESPONSE='{"results":[{"id":"link-1","status":"failed","dimensions":{"environment":"development"}}]}'
  run_cleanup
  assert_equal "$(deleted)" "0"
}

@test "application_identity_cleanup: archived and cancelled links do not count" {
  export NP_LINK_LIST_RESPONSE='{"results":[{"id":"link-1","status":"archived"},{"id":"link-2","status":"cancelled"}]}'

  run_cleanup

  assert_equal "$(deleted)" "1"
}

@test "application_identity_cleanup: scopes that cannot be listed keep it" {
  export NP_SCOPE_LIST_EXIT_CODE=1

  run_cleanup

  assert_equal "$(deleted)" "0"
  assert_contains "$output" "Could not list the scopes"
}

@test "application_identity_cleanup: an unreadable scope list keeps it" {
  export NP_SCOPE_LIST_RESPONSE='not json'

  run_cleanup

  assert_equal "$(deleted)" "0"
}

@test "application_identity_cleanup: links that cannot be listed keep it" {
  export NP_LINK_LIST_EXIT_CODE=1

  run_cleanup

  assert_equal "$(deleted)" "0"
  assert_contains "$output" "Could not list the service links"
}

@test "application_identity_cleanup: an identity with other tags is left alone" {
  export AZ_IDENTITY='{"id":"x","clientId":"y","tags":{"application_id":"99","environment":"development"}}'

  run_cleanup

  assert_equal "$(deleted)" "0"
  run grep -c '^scope list' "$NP_CALL_LOG"
  assert_equal "$output" "0"
}

@test "application_identity_cleanup: nothing to do when the identity does not exist" {
  unset AZ_IDENTITY

  run_cleanup

  assert_equal "$(deleted)" "0"
  assert_contains "$output" "does not exist"
}

@test "application_identity_cleanup: nothing to do when the feature is off or the scope has no environment" {
  set_scope_configuration '{"runtime":{"application_identity":false}}'
  run_cleanup
  run grep -c '^identity' "$AZ_CALL_LOG"
  assert_equal "$output" "0"

  set_scope_configuration '{}'
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.scope.dimensions.environment)')
  run_cleanup
  run grep -c '^identity' "$AZ_CALL_LOG"
  assert_equal "$output" "0"
}

@test "application_identity_cleanup: a failure to read or delete never fails the action" {
  export AZ_FAIL_ON="identity delete"
  run_cleanup
  assert_contains "$output" "Could not remove the identity"

  export AZ_FAIL_ON="identity show" AZ_FAIL_MESSAGE="AuthorizationFailed"
  run_cleanup
  assert_contains "$output" "Could not read the identity"
}
