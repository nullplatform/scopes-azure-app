#!/usr/bin/env bats
# Unit tests for deployment/scripts/swap_slots

load ../resources/test_helper

setup() {
  common_setup
  export AZURE_RESOURCE_GROUP="apps-rg" APP_NAME="my-app"
}
teardown() { common_teardown; }

@test "swap_slots: swaps staging into production, then clears the traffic routing" {
  export AZ_STAGING_SLOT="staging"

  run bash -c 'source "$PROJECT_DIR/scripts/swap_slots"'

  assert_equal "$status" "0"
  assert_contains "$output" "Production now serves the new release"
  assert_command_order "$AZ_CALL_LOG" \
    "webapp deployment slot swap --resource-group apps-rg --name my-app --slot staging --target-slot production" \
    "webapp traffic-routing clear --resource-group apps-rg --name my-app"
}

@test "swap_slots: without a staging slot there is nothing to swap" {
  run bash -c 'source "$PROJECT_DIR/scripts/swap_slots"; echo "workflow continues"'

  assert_equal "$status" "0"
  assert_contains "$output" "nothing to swap"
  assert_contains "$output" "workflow continues"
  [[ "$(cat "$AZ_CALL_LOG")" != *"slot swap"* ]]
}

@test "swap_slots: a failed swap fails the action with Azure's error" {
  export AZ_STAGING_SLOT="staging" AZ_FAIL_ON="slot swap" AZ_FAIL_MESSAGE="Cannot swap: warm-up request failed"

  run bash -c 'source "$PROJECT_DIR/scripts/swap_slots"'

  assert_equal "$status" "1"
  assert_contains "$output" "The slot swap failed"
  assert_contains "$output" "warm-up request failed"
  [[ "$(cat "$AZ_CALL_LOG")" != *"traffic-routing clear"* ]]
}
