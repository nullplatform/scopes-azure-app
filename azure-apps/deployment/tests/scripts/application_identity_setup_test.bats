#!/usr/bin/env bats
# Unit tests for deployment/scripts/application_identity_setup

load ../resources/test_helper

IDENTITY_ID="/subscriptions/sub-1/resourceGroups/apps-rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/np-4-development"

setup() {
  common_setup
  export AZURE_RESOURCE_GROUP="apps-rg" AZURE_LOCATION="westus3"
  export TOFU_VARIABLES='{"app_name":"my-app"}'
}
teardown() { common_teardown; }

run_setup() {
  source "$PROJECT_DIR/scripts/application_identity_setup" >/dev/null
}

existing_identity() {
  jq -cn --arg id "$IDENTITY_ID" --argjson tags "$1" '{id: $id, clientId: "33333333-3333-3333-3333-333333333333", tags: $tags}'
}

@test "application_identity_setup: creates np-<application id>-<environment> when it does not exist" {
  run_setup

  assert_equal "$(tofu_variable .application_identity_id)" "$IDENTITY_ID"
  assert_equal "$(tofu_variable .application_identity_client_id)" "22222222-2222-2222-2222-222222222222"
  assert_equal "$(tofu_variable .app_name)" "my-app"

  create_call=$(grep '^identity create' "$AZ_CALL_LOG")
  assert_contains "$create_call" "--name np-4-development"
  assert_contains "$create_call" "--resource-group apps-rg"
  assert_contains "$create_call" "--location westus3"
  assert_contains "$create_call" "application_id=4"
  assert_contains "$create_call" "environment=development"
  assert_contains "$create_call" "nullplatform=true"
}

@test "application_identity_setup: the tags do not name the scope, which is one of several" {
  run_setup

  create_call=$(grep '^identity create' "$AZ_CALL_LOG")
  [[ "$create_call" != *"scope"* ]]
}

@test "application_identity_setup: reuses the identity a link or another scope created" {
  export AZ_IDENTITY=$(existing_identity '{"application_id":"4","environment":"development"}')

  run_setup

  assert_equal "$(tofu_variable .application_identity_id)" "$IDENTITY_ID"
  assert_equal "$(tofu_variable .application_identity_client_id)" "33333333-3333-3333-3333-333333333333"
  run grep -c '^identity create' "$AZ_CALL_LOG"
  assert_equal "$output" "0"
}

@test "application_identity_setup: the id az returns with resourcegroups in lowercase is given to tofu as resourceGroups" {
  export AZ_IDENTITY=$(existing_identity '{"application_id":"4","environment":"development"}' | jq -c '.id |= sub("resourceGroups"; "resourcegroups")')

  run_setup

  assert_equal "$(tofu_variable .application_identity_id)" "$IDENTITY_ID"
}

@test "application_identity_setup: an identity with the name and other tags is an error" {
  export AZ_IDENTITY=$(existing_identity '{"application_id":"99","environment":"development"}')

  run bash -c 'source "$PROJECT_DIR/scripts/application_identity_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "is not the one of this application"
  assert_contains "$output" "application_id=4"
}

@test "application_identity_setup: an identity with the name and no tags is an error" {
  export AZ_IDENTITY=$(existing_identity 'null')

  run bash -c 'source "$PROJECT_DIR/scripts/application_identity_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "is not the one of this application"
}

@test "application_identity_setup: the environment is lowercased" {
  CONTEXT=$(echo "$CONTEXT" | jq '.scope.dimensions.environment = "Production"')

  run_setup

  assert_contains "$(grep '^identity create' "$AZ_CALL_LOG")" "--name np-4-production"
}

@test "application_identity_setup: a scope without the environment dimension fails with how to fix it" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.scope.dimensions.environment)')

  run bash -c 'source "$PROJECT_DIR/scripts/application_identity_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "no 'environment' dimension"
  assert_contains "$output" "runtime.application_identity"
  run grep -c '^identity' "$AZ_CALL_LOG"
  assert_equal "$output" "0"
}

@test "application_identity_setup: an environment that does not fit in a name fails, and is not rewritten" {
  CONTEXT=$(echo "$CONTEXT" | jq '.scope.dimensions.environment = "pre prod_1"')

  run bash -c 'source "$PROJECT_DIR/scripts/application_identity_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "pre prod_1"
  run grep -c '^identity' "$AZ_CALL_LOG"
  assert_equal "$output" "0"
}

@test "application_identity_setup: runtime.application_identity false gives the apps no identity" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.scope.dimensions.environment)')
  set_scope_configuration '{"runtime":{"application_identity":false}}'

  run_setup

  assert_empty "$(tofu_variable .application_identity_id)"
  assert_empty "$(tofu_variable .application_identity_client_id)"
  run grep -c '^identity' "$AZ_CALL_LOG"
  assert_equal "$output" "0"
}

@test "application_identity_setup: ENABLE_APPLICATION_IDENTITY is the fallback of the scope configuration" {
  export ENABLE_APPLICATION_IDENTITY="false"

  run_setup

  assert_empty "$(tofu_variable .application_identity_id)"
}

@test "application_identity_setup: a destroy does not create the identity" {
  export TOFU_ACTION="destroy"

  run_setup

  assert_empty "$(tofu_variable .application_identity_id)"
  run grep -c '^identity create' "$AZ_CALL_LOG"
  assert_equal "$output" "0"
}

@test "application_identity_setup: a destroy of a scope without environment goes on" {
  export TOFU_ACTION="destroy"
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.scope.dimensions.environment)')

  run_setup

  assert_empty "$(tofu_variable .application_identity_id)"
}

@test "application_identity_setup: a destroy still detaches an identity that exists" {
  export TOFU_ACTION="destroy"
  export AZ_IDENTITY=$(existing_identity '{"application_id":"4","environment":"development"}')

  run_setup

  assert_equal "$(tofu_variable .application_identity_id)" "$IDENTITY_ID"
}

@test "application_identity_setup: an identity that cannot be read fails with az's message" {
  export AZ_FAIL_ON="identity show" AZ_FAIL_MESSAGE="AuthorizationFailed: no permission"

  run bash -c 'source "$PROJECT_DIR/scripts/application_identity_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "Could not read the identity"
  assert_contains "$output" "AuthorizationFailed"
}

@test "application_identity_setup: an identity that cannot be created fails with az's message" {
  export AZ_FAIL_ON="identity create" AZ_FAIL_MESSAGE="AuthorizationFailed: cannot write"

  run bash -c 'source "$PROJECT_DIR/scripts/application_identity_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "Could not create the identity"
  assert_contains "$output" "AuthorizationFailed"
}
