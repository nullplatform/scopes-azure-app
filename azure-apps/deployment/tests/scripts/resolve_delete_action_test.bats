#!/usr/bin/env bats
# Unit tests for deployment/scripts/resolve_delete_action

load ../resources/test_helper

RELEASE="DOCKER|myregistry.azurecr.io/tools/automation:v1.0.0"
NEWER="DOCKER|myregistry.azurecr.io/tools/automation:v2.0.0"

setup() {
  common_setup
  export AZURE_RESOURCE_GROUP="apps-rg" APP_NAME="my-app" DEPLOYMENT_ID=8
  export TOFU_VARIABLES='{"app_name":"my-app","enable_staging_slot":true}'
}
teardown() { common_teardown; }

run_resolve() {
  source "$PROJECT_DIR/scripts/resolve_delete_action" >/dev/null
}

@test "resolve_delete_action: production runs the deployment, so it goes back to the placeholder" {
  export AZ_PRODUCTION_IMAGE="$RELEASE"

  run_resolve

  assert_equal "$TOFU_ACTION" "apply"
  assert_equal "$(tofu_variable .preserve_production_image)" "false"
  assert_equal "$(tofu_variable .enable_staging_slot)" "false"
}

@test "resolve_delete_action: the staging slot runs the deployment, so only the slot goes" {
  export AZ_PRODUCTION_IMAGE="$NEWER" AZ_STAGING_IMAGE="$RELEASE"

  run_resolve

  assert_equal "$TOFU_ACTION" "apply"
  assert_equal "$(tofu_variable .preserve_production_image)" "true"
  assert_equal "$(tofu_variable .enable_staging_slot)" "false"
}

@test "resolve_delete_action: a newer deployment is serving, so nothing changes" {
  export AZ_PRODUCTION_IMAGE="$NEWER"

  run_resolve

  assert_equal "$TOFU_ACTION" "skip"
}

@test "resolve_delete_action: an old deployment never removes the slot of one in progress" {
  export AZ_PRODUCTION_IMAGE="$NEWER" AZ_STAGING_IMAGE="DOCKER|myregistry.azurecr.io/tools/automation:v3.0.0"

  run_resolve

  assert_equal "$TOFU_ACTION" "skip"
}

@test "resolve_delete_action: the App Service does not exist, so nothing changes" {
  run_resolve

  assert_equal "$TOFU_ACTION" "skip"
}

@test "resolve_delete_action: a deployment without an image changes nothing" {
  export AZ_PRODUCTION_IMAGE="$RELEASE"
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.asset)')

  run_resolve

  assert_equal "$TOFU_ACTION" "skip"
}

@test "resolve_delete_action: reads production and the staging slot" {
  export AZ_PRODUCTION_IMAGE="$RELEASE"

  run_resolve

  assert_contains "$(cat "$AZ_CALL_LOG")" "webapp config show --resource-group apps-rg --name my-app --query linuxFxVersion"
  assert_contains "$(cat "$AZ_CALL_LOG")" "webapp config show --resource-group apps-rg --name my-app --slot staging"
}

@test "resolve_delete_action: says what it found" {
  export AZ_PRODUCTION_IMAGE="$NEWER"

  run bash -c 'source "$PROJECT_DIR/scripts/resolve_delete_action"'

  assert_equal "$status" "0"
  assert_contains "$output" "production runs:  $NEWER"
  assert_contains "$output" "Nothing runs this deployment anymore"
}
