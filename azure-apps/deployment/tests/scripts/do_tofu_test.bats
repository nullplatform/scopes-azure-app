#!/usr/bin/env bats
# Unit tests for deployment/scripts/do_tofu

load ../resources/test_helper

setup() {
  common_setup

  # A tofu that records its calls and answers "output -json".
  TOFU_BIN_DIR="$TEST_OUTPUT_DIR/bin"
  mkdir -p "$TOFU_BIN_DIR"
  export TOFU_CALL_LOG="$TEST_OUTPUT_DIR/tofu_calls.log"
  : > "$TOFU_CALL_LOG"
  cat > "$TOFU_BIN_DIR/tofu" <<'MOCK'
#!/bin/bash
echo "$*" >> "$TOFU_CALL_LOG"
for arg in "$@"; do
  case "$arg" in
    -var-file=*) cp "${arg#-var-file=}" "$TOFU_CALL_LOG.varfile" ;;
  esac
done
if [[ "$*" == *"output -json"* ]]; then
  echo '{"app_service_default_hostname":{"sensitive":false,"value":"my-app.azurewebsites.net"},"production_container":{"sensitive":true,"value":"{\"registry_password\":\"secret\"}"}}'
  exit 0
fi
if [ -n "${TOFU_FAIL_ON:-}" ] && [[ "$*" == *"$TOFU_FAIL_ON"* ]]; then
  exit 1
fi
exit 0
MOCK
  chmod +x "$TOFU_BIN_DIR/tofu"
  export PATH="$TOFU_BIN_DIR:$PATH"

  export SCOPE_ID=7 APP_NAME="my-app"
  export OUTPUT_DIR="$TEST_OUTPUT_DIR/output/7"
  export TF_WORKING_DIR="$OUTPUT_DIR/terraform"
  mkdir -p "$TF_WORKING_DIR"
  export TOFU_VARIABLES='{"app_name":"my-app","docker_registry_password":"secret"}'
  export TOFU_INIT_VARIABLES="-backend-config=key=state-key -backend-config=container_name=tfstate"
}
teardown() { common_teardown; }

@test "do_tofu: copies the modules and runs init then apply" {
  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"'

  assert_equal "$status" "0"
  assert_file_exists "$TF_WORKING_DIR/app_service.tf"
  assert_equal "$(sed -n 1p "$TOFU_CALL_LOG")" "-chdir=$TF_WORKING_DIR init -input=false -reconfigure -backend-config=key=state-key -backend-config=container_name=tfstate"
  assert_equal "$(sed -n 2p "$TOFU_CALL_LOG")" "-chdir=$TF_WORKING_DIR apply -input=false -auto-approve -var-file=$OUTPUT_DIR/tofu.tfvars.json"
}

@test "do_tofu: hands the variables to tofu and removes the file afterwards" {
  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"'

  assert_equal "$status" "0"
  assert_equal "$(jq -r .app_name "$TOFU_CALL_LOG.varfile")" "my-app"
  assert_file_not_exists "$OUTPUT_DIR/tofu.tfvars.json"
}

@test "do_tofu: removes the variables file when tofu fails, and fails" {
  export TOFU_FAIL_ON="apply"

  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"'

  assert_equal "$status" "1"
  assert_contains "$output" "tofu apply failed"
  assert_file_not_exists "$OUTPUT_DIR/tofu.tfvars.json"
}

@test "do_tofu: a failed init stops before the apply" {
  export TOFU_FAIL_ON="init"

  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"'

  assert_equal "$status" "1"
  assert_equal "$(wc -l < "$TOFU_CALL_LOG" | tr -d ' ')" "1"
}

@test "do_tofu: exports the outputs of an apply, without the sensitive ones" {
  source "$PROJECT_DIR/scripts/do_tofu" >/dev/null

  assert_equal "$(echo "$TOFU_OUTPUTS" | jq -r .app_service_default_hostname)" "my-app.azurewebsites.net"
  assert_equal "$(echo "$TOFU_OUTPUTS" | jq -r 'has("production_container")')" "false"
}

@test "do_tofu: destroy runs destroy and exports no outputs" {
  export TOFU_ACTION=destroy

  source "$PROJECT_DIR/scripts/do_tofu" >/dev/null

  assert_contains "$(sed -n 2p "$TOFU_CALL_LOG")" "destroy -input=false -auto-approve"
  assert_equal "$TOFU_OUTPUTS" "{}"
  [[ "$(cat "$TOFU_CALL_LOG")" != *"output -json"* ]]
}

@test "do_tofu: skip runs nothing and lets the workflow continue" {
  export TOFU_ACTION=skip

  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"; echo "after:$TOFU_OUTPUTS"'

  assert_equal "$status" "0"
  assert_contains "$output" "Skipping OpenTofu"
  assert_contains "$output" "after:{}"
  assert_equal "$(wc -l < "$TOFU_CALL_LOG" | tr -d ' ')" "0"
}

@test "do_tofu: a file left by a previous version of the scope is not applied" {
  echo "# stale" > "$TF_WORKING_DIR/removed_in_this_version.tf"

  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"'

  assert_equal "$status" "0"
  assert_file_not_exists "$TF_WORKING_DIR/removed_in_this_version.tf"
}

@test "do_tofu: adds the custom modules on top" {
  mkdir -p "$TEST_OUTPUT_DIR/custom"
  echo "# override" > "$TEST_OUTPUT_DIR/custom/provider_override.tf"
  export CUSTOM_TOFU_MODULES="$TEST_OUTPUT_DIR/custom"

  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"'

  assert_equal "$status" "0"
  assert_file_exists "$TF_WORKING_DIR/provider_override.tf"
}

@test "do_tofu: fails when the modules directory has no .tf files" {
  export TOFU_PATH="$TEST_OUTPUT_DIR/empty"
  mkdir -p "$TOFU_PATH"

  run bash -c 'source "$PROJECT_DIR/scripts/do_tofu"'

  assert_equal "$status" "1"
  assert_contains "$output" "No .tf files found"
}
