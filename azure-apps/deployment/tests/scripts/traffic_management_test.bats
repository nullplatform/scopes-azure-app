#!/usr/bin/env bats
# Unit tests for deployment/scripts/traffic_management

load ../resources/test_helper

setup() {
  common_setup
  export AZURE_RESOURCE_GROUP="apps-rg" APP_NAME="my-app"
}
teardown() { common_teardown; }

@test "traffic_management: moves the percentage the deployment asks for" {
  CONTEXT=$(echo "$CONTEXT" | jq '.deployment.strategy_data.desired_switched_traffic = 30')

  run bash -c 'source "$PROJECT_DIR/scripts/traffic_management"'

  assert_equal "$status" "0"
  assert_contains "$output" "production=70% staging=30%"
  assert_contains "$(cat "$AZ_CALL_LOG")" "webapp traffic-routing set --resource-group apps-rg --name my-app --distribution staging=30"
}

@test "traffic_management: zero clears the routing" {
  run bash -c 'source "$PROJECT_DIR/scripts/traffic_management"'

  assert_equal "$status" "0"
  assert_contains "$(cat "$AZ_CALL_LOG")" "webapp traffic-routing clear --resource-group apps-rg --name my-app"
  [[ "$(cat "$AZ_CALL_LOG")" != *"traffic-routing set"* ]]
}

@test "traffic_management: the workflow's percentage wins over the deployment's" {
  CONTEXT=$(echo "$CONTEXT" | jq '.deployment.strategy_data.desired_switched_traffic = 30')
  export STAGING_TRAFFIC_PERCENT=0

  run bash -c 'source "$PROJECT_DIR/scripts/traffic_management"'

  assert_equal "$status" "0"
  assert_contains "$(cat "$AZ_CALL_LOG")" "traffic-routing clear"
}

@test "traffic_management: all the traffic can go to staging" {
  export STAGING_TRAFFIC_PERCENT=100

  run bash -c 'source "$PROJECT_DIR/scripts/traffic_management"'

  assert_equal "$status" "0"
  assert_contains "$(cat "$AZ_CALL_LOG")" "--distribution staging=100"
}

@test "traffic_management: rejects a percentage out of range" {
  export STAGING_TRAFFIC_PERCENT=150

  run bash -c 'source "$PROJECT_DIR/scripts/traffic_management"'

  assert_equal "$status" "1"
  assert_contains "$output" "Invalid traffic percentage '150'"
}

@test "traffic_management: rejects a percentage that is not a number" {
  export STAGING_TRAFFIC_PERCENT="half"

  run bash -c 'source "$PROJECT_DIR/scripts/traffic_management"'

  assert_equal "$status" "1"
  assert_contains "$output" "Invalid traffic percentage 'half'"
}

@test "traffic_management: an az failure fails the action" {
  export STAGING_TRAFFIC_PERCENT=50 AZ_FAIL_ON="traffic-routing set"

  run bash -c 'source "$PROJECT_DIR/scripts/traffic_management"'

  assert_equal "$status" "1"
}
