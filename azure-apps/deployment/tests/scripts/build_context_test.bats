#!/usr/bin/env bats
# Unit tests for deployment/scripts/build_context

load ../resources/test_helper

setup() { common_setup; }
teardown() { common_teardown; }

run_build_context() {
  source "$PROJECT_DIR/scripts/build_context" >/dev/null
}

@test "build_context: extracts ids and exports the state key" {
  run_build_context

  assert_equal "$SCOPE_ID" "7"
  assert_equal "$DEPLOYMENT_ID" "8"
  assert_equal "$STATE_KEY" "nullplatform/scopes/azure-apps/tools/automation/development-tools-7"
  assert_equal "$(tofu_variable .state_key)" "$STATE_KEY"
}

@test "build_context: names the app <namespace>-<application>-<scope>-<scope id>" {
  run_build_context

  assert_equal "$APP_NAME" "tools-automation-development-tools-7"
  assert_equal "$(tofu_variable .app_name)" "tools-automation-development-tools-7"
}

@test "build_context: resolves the scope's own configuration by specification and deepest NRN" {
  run_build_context

  assert_equal "$(echo "$CONTEXT" | jq -r '.providers["scope-configurations"].provider.azure_subscription_id')" "test-subscription-id"
  assert_contains "$(cat "$NP_CALL_LOG")" "provider list --nrn organization=1:account=2:namespace=3:application=4:scope=7 --categories scope-configurations --show-ascendants --dimensions"
  assert_contains "$(cat "$NP_CALL_LOG")" "country:argentina,environment:development"
}

@test "build_context: keeps the context when the scope has no configuration of its own" {
  export NP_SCOPE_CONFIGURATION_RESPONSE="$TEST_OUTPUT_DIR/empty.json"
  echo '{"results":[]}' > "$NP_SCOPE_CONFIGURATION_RESPONSE"

  run_build_context

  assert_equal "$(echo "$CONTEXT" | jq -r '.providers["scope-configurations"] // "none"')" "none"
}

@test "build_context: maps memory to the plan SKU" {
  run_build_context

  assert_equal "$(tofu_variable .sku_name)" "P1v3"
}

@test "build_context: runtime.sku_by_memory replaces the SKU of a memory size" {
  export NP_SCOPE_CONFIGURATION_RESPONSE="$TEST_OUTPUT_DIR/config.json"
  echo '{"results":[{"nrn":"organization=1","specification_id":"spec-azure-apps","attributes":{"runtime":{"sku_by_memory":{"8":"P0v3"}}}}]}' > "$NP_SCOPE_CONFIGURATION_RESPONSE"

  run_build_context

  assert_equal "$(tofu_variable .sku_name)" "P0v3"
}

@test "build_context: autoscaling scope passes its range and thresholds" {
  run_build_context

  assert_equal "$(tofu_variable .enable_autoscaling)" "true"
  assert_equal "$(tofu_variable .autoscale_min_instances)" "2"
  assert_equal "$(tofu_variable .autoscale_max_instances)" "5"
  assert_equal "$(tofu_variable .cpu_scale_out_threshold)" "75"
  assert_equal "$(tofu_variable .memory_scale_out_threshold)" "80"
}

@test "build_context: memory scaling is off unless the scope enables it" {
  run_build_context
  assert_equal "$(tofu_variable .enable_memory_autoscaling)" "false"

  CONTEXT=$(echo "$CONTEXT" | jq '.scope.capabilities.autoscaling.target_memory_enabled = true')
  run_build_context
  assert_equal "$(tofu_variable .enable_memory_autoscaling)" "true"
}

@test "build_context: fixed scope passes its instance count" {
  CONTEXT=$(echo "$CONTEXT" | jq '.scope.capabilities.scaling_type = "fixed" | .scope.capabilities.fixed_instances = 3')

  run_build_context

  assert_equal "$(tofu_variable .enable_autoscaling)" "false"
  assert_equal "$(tofu_variable .instance_count)" "3"
}

@test "build_context: a scope without capabilities gets the specification defaults" {
  CONTEXT=$(echo "$CONTEXT" | jq '.scope.capabilities = {}')

  run_build_context

  assert_equal "$(tofu_variable .sku_name)" "S1"
  assert_equal "$(tofu_variable .instance_count)" "1"
  assert_equal "$(tofu_variable .enable_autoscaling)" "false"
  assert_equal "$(tofu_variable .websockets_enabled)" "false"
  assert_equal "$(tofu_variable .health_check_path)" ""
}

@test "build_context: passes the health check" {
  run_build_context

  assert_equal "$HEALTH_CHECK_PATH" "/healthz"
  assert_equal "$(tofu_variable .health_check_path)" "/healthz"
  assert_equal "$(tofu_variable .health_check_eviction_time_in_min)" "5"
}

@test "build_context: application parameters become a JSON string of app settings" {
  run_build_context

  assert_equal "$(tofu_variable '.parameter_json | fromjson | .DATABASE_URL')" "postgres://localhost:5432/db"
  assert_equal "$(tofu_variable '.parameter_json | fromjson | .LOG_LEVEL')" "info"
}

@test "build_context: no parameters is an empty object" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.parameters)')

  run_build_context

  assert_equal "$(tofu_variable .parameter_json)" "{}"
}

@test "build_context: lifecycle flags default to off and follow the workflow" {
  run_build_context
  assert_equal "$(tofu_variable .enable_staging_slot)" "false"
  assert_equal "$(tofu_variable .preserve_production_image)" "false"

  export ENABLE_STAGING_SLOT=true PRESERVE_PRODUCTION_IMAGE=true
  run_build_context
  assert_equal "$(tofu_variable .enable_staging_slot)" "true"
  assert_equal "$(tofu_variable .preserve_production_image)" "true"
}

@test "build_context: tags identify the scope and never carry the deployment id" {
  run_build_context

  assert_equal "$(tofu_variable .resource_tags.scope_id)" "7"
  assert_equal "$(tofu_variable .resource_tags.application)" "automation"
  assert_equal "$(tofu_variable .resource_tags.nullplatform)" "true"
  assert_equal "$(tofu_variable '.resource_tags | has("deployment_id")')" "false"
}

@test "build_context: platform settings default to secure values" {
  run_build_context

  assert_equal "$(tofu_variable .https_only)" "true"
  assert_equal "$(tofu_variable .minimum_tls_version)" "1.2"
  assert_equal "$(tofu_variable .ftps_state)" "Disabled"
  assert_equal "$(tofu_variable .always_on)" "true"
  assert_equal "$(tofu_variable .enable_system_identity)" "true"
  assert_equal "$(tofu_variable .enable_application_insights)" "false"
  assert_equal "$(tofu_variable .enable_alerts)" "false"
}

@test "build_context: the scope configuration turns platform settings off and on" {
  export NP_SCOPE_CONFIGURATION_RESPONSE="$TEST_OUTPUT_DIR/config.json"
  echo '{"results":[{"nrn":"organization=1","specification_id":"spec-azure-apps","attributes":{"runtime":{"always_on":false,"system_identity":false,"user_assigned_identity_ids":["/id/one"]},"observability":{"application_insights":true,"alerts":true,"alert_email_recipients":["ops@example.com"],"log_analytics_retention_days":90}}}]}' > "$NP_SCOPE_CONFIGURATION_RESPONSE"

  run_build_context

  assert_equal "$(tofu_variable .always_on)" "false"
  assert_equal "$(tofu_variable .enable_system_identity)" "false"
  assert_equal "$(tofu_variable '.user_assigned_identity_ids[0]')" "/id/one"
  assert_equal "$(tofu_variable .enable_application_insights)" "true"
  assert_equal "$(tofu_variable .enable_alerts)" "true"
  assert_equal "$(tofu_variable '.alert_email_recipients[0]')" "ops@example.com"
  assert_equal "$(tofu_variable .log_analytics_retention_days)" "90"
}

@test "build_context: the scope configuration wins over the environment" {
  export ALWAYS_ON=true
  export NP_SCOPE_CONFIGURATION_RESPONSE="$TEST_OUTPUT_DIR/config.json"
  echo '{"results":[{"nrn":"organization=1","specification_id":"spec-azure-apps","attributes":{"runtime":{"always_on":false}}}]}' > "$NP_SCOPE_CONFIGURATION_RESPONSE"

  run_build_context

  assert_equal "$(tofu_variable .always_on)" "false"
}

@test "build_context: only passes variables the modules declare" {
  run_build_context

  declared=$(grep -oE '^variable "[a-z0-9_]+"' "$PROJECT_DIR/modules/variables.tf" | sed -E 's/variable "(.*)"/\1/' | sort)
  passed=$(echo "$TOFU_VARIABLES" | jq -r 'keys[]' | sort)
  undeclared=$(comm -13 <(echo "$declared") <(echo "$passed"))

  assert_empty "$undeclared"
}

@test "build_context: creates the working directory under NP_OUTPUT_DIR" {
  run_build_context

  assert_equal "$OUTPUT_DIR" "$TEST_OUTPUT_DIR/output/7"
  assert_directory_exists "$TF_WORKING_DIR"
}

@test "build_context: a scope action has no deployment id" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.deployment)')

  run_build_context

  assert_empty "$DEPLOYMENT_ID"
}
