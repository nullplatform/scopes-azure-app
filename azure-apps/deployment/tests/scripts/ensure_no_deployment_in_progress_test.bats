#!/usr/bin/env bats
# Unit tests for deployment/scripts/ensure_no_deployment_in_progress

load ../resources/test_helper

setup() {
  common_setup
  export AZURE_RESOURCE_GROUP="apps-rg" APP_NAME="my-app"
}
teardown() { common_teardown; }

@test "ensure_no_deployment_in_progress: passes without a staging slot" {
  run bash -c 'source "$PROJECT_DIR/scripts/ensure_no_deployment_in_progress"'

  assert_equal "$status" "0"
  assert_contains "$output" "No deployment in progress"
}

@test "ensure_no_deployment_in_progress: refuses the update while a slot exists" {
  export AZ_STAGING_SLOT="staging"

  run bash -c 'source "$PROJECT_DIR/scripts/ensure_no_deployment_in_progress"'

  assert_equal "$status" "1"
  assert_contains "$output" "blue-green deployment in progress"
  assert_contains "$output" "Finalize or roll back"
}
