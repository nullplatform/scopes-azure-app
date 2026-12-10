#!/usr/bin/env bats
# Unit tests for the root entrypoint and the service/ dispatchers: which
# workflow each notification runs.

setup() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  AZURE_APPS_DIR="$(cd "$TEST_DIR/../../.." && pwd)"
  PROJECT_ROOT="$(cd "$AZURE_APPS_DIR/.." && pwd)"
  source "$PROJECT_ROOT/testing/assertions.sh"

  TEST_OUTPUT_DIR=$(mktemp -d)
  export NP_CALL_LOG="$TEST_OUTPUT_DIR/np_calls.log"
  : > "$NP_CALL_LOG"

  # np that records its call and, like the real one, runs --script.
  mkdir -p "$TEST_OUTPUT_DIR/bin"
  cat > "$TEST_OUTPUT_DIR/bin/np" <<'MOCK'
#!/bin/bash
echo "$*" >> "$NP_CALL_LOG"
for arg in "$@"; do
  case "$arg" in
    --script=*) exec "${arg#--script=}" ;;
  esac
done
MOCK
  chmod +x "$TEST_OUTPUT_DIR/bin/np"
  export PATH="$TEST_OUTPUT_DIR/bin:$PATH"
  unset NP_API_KEY NULLPLATFORM_API_KEY
}

teardown() {
  rm -rf "$TEST_OUTPUT_DIR"
}

run_entrypoint() {
  export NP_ACTION_CONTEXT="{\"notification\":$1}"
  shift
  run "$PROJECT_ROOT/entrypoint" --service-path="$AZURE_APPS_DIR" "$@"
}

assert_runs_workflow() {
  assert_equal "$status" "0"
  assert_contains "$(cat "$NP_CALL_LOG")" "--workflow $AZURE_APPS_DIR/$1"
}

@test "entrypoint: fails without an action context" {
  unset NP_ACTION_CONTEXT

  run "$PROJECT_ROOT/entrypoint" --service-path="$AZURE_APPS_DIR"

  assert_equal "$status" "1"
  assert_contains "$output" "NP_ACTION_CONTEXT is not set"
}

@test "entrypoint: fails without --service-path and on an unknown argument" {
  export NP_ACTION_CONTEXT='{"notification":{}}'

  run "$PROJECT_ROOT/entrypoint"
  assert_equal "$status" "1"
  assert_contains "$output" "--service-path is required"

  run "$PROJECT_ROOT/entrypoint" --service-path="$AZURE_APPS_DIR" --verbose
  assert_equal "$status" "1"
  assert_contains "$output" "Unknown argument: --verbose"
}

@test "entrypoint: scope actions run the scope workflows" {
  run_entrypoint '{"action":"service:action:create","type":"create","slug":"create-scope","parameters":{"scope_id":7}}'
  assert_runs_workflow "scope/workflows/create.yaml --build-context --include-secrets"

  run_entrypoint '{"action":"service:action:create","type":"custom","slug":"update-scope","parameters":{"scope_id":7}}'
  assert_runs_workflow "scope/workflows/update.yaml"

  run_entrypoint '{"action":"service:action:create","type":"custom","slug":"delete-scope","parameters":{"scope_id":7}}'
  assert_runs_workflow "scope/workflows/delete.yaml"
}

@test "entrypoint: deployment actions run the deployment workflows" {
  for pair in start-initial:initial start-blue-green:blue_green switch-traffic:switch_traffic \
    finalize-blue-green:finalize rollback-deployment:rollback delete-deployment:delete; do
    run_entrypoint "{\"action\":\"service:action:create\",\"type\":\"custom\",\"slug\":\"${pair%%:*}\",\"parameters\":{\"scope_id\":7,\"deployment_id\":8}}"
    assert_runs_workflow "deployment/workflows/${pair##*:}.yaml"
  done
}

@test "entrypoint: every action of the service specification has a workflow" {
  for slug in $(grep -oE '"slug": *"[a-z-]+"' "$AZURE_APPS_DIR"/specs/actions/*.json.tpl | sed -E 's/.*"([a-z-]+)"$/\1/' | sort -u); do
    case "$slug" in
      create-scope) context='{"type":"create","slug":"create-scope","parameters":{"scope_id":7}}' ;;
      *-scope) context="{\"type\":\"custom\",\"slug\":\"$slug\",\"parameters\":{\"scope_id\":7}}" ;;
      *) context="{\"type\":\"custom\",\"slug\":\"$slug\",\"parameters\":{\"scope_id\":7,\"deployment_id\":8}}" ;;
    esac
    run_entrypoint "$context"
    assert_equal "$slug:$status" "$slug:0"
  done
}

@test "entrypoint: telemetry requests run their workflow without build context" {
  run_entrypoint '{"action":"instance:data","arguments":{"scope_id":"7"}}'
  assert_runs_workflow "instance/workflows/list.yaml"
  [[ "$(cat "$NP_CALL_LOG")" != *"--build-context"* ]]

  run_entrypoint '{"action":"log:read","arguments":{"scope_id":"7"}}'
  assert_runs_workflow "log/workflows/log.yaml"

  run_entrypoint '{"action":"metric:list","arguments":{"scope_id":"7"}}'
  assert_runs_workflow "metric/workflows/list.yaml"

  run_entrypoint '{"action":"metric:data","arguments":{"scope_id":"7"}}'
  assert_runs_workflow "metric/workflows/metric.yaml"
}

@test "entrypoint: a service action is never answered by a telemetry workflow" {
  run_entrypoint '{"action":"log:read","type":"custom","slug":"delete-scope","parameters":{"scope_id":7}}'

  assert_runs_workflow "scope/workflows/delete.yaml"
}

@test "entrypoint: parameter requests fail, the scope stores no parameters" {
  run_entrypoint '{"action":"parameter:store","arguments":{"scope_id":"7"}}'

  assert_equal "$status" "1"
  assert_contains "$output" "This scope does not store parameters"
}

@test "entrypoint: an action slug cannot select a workflow outside its folder" {
  run_entrypoint '{"type":"custom","slug":"../../instance/workflows/list","parameters":{"scope_id":7}}'

  assert_equal "$status" "1"
  assert_contains "$output" "Invalid scope action"
}

@test "entrypoint: an unknown action fails naming the workflow it expected" {
  run_entrypoint '{"type":"custom","slug":"restart","parameters":{"scope_id":7,"deployment_id":8}}'

  assert_equal "$status" "1"
  assert_contains "$output" "No workflow for deployment action 'restart'"
}

@test "entrypoint: overrides are layered on the workflow that has one" {
  mkdir -p "$TEST_OUTPUT_DIR/overrides/deployment/workflows"
  echo "steps: []" > "$TEST_OUTPUT_DIR/overrides/deployment/workflows/initial.yaml"

  run_entrypoint '{"type":"custom","slug":"start-initial","parameters":{"scope_id":7,"deployment_id":8}}' --overrides-path="$TEST_OUTPUT_DIR/overrides"
  assert_contains "$(cat "$NP_CALL_LOG")" "--overrides $TEST_OUTPUT_DIR/overrides/deployment/workflows/initial.yaml"

  : > "$NP_CALL_LOG"
  run_entrypoint '{"type":"custom","slug":"start-blue-green","parameters":{"scope_id":7,"deployment_id":8}}' --overrides-path="$TEST_OUTPUT_DIR/overrides"
  [[ "$(cat "$NP_CALL_LOG")" != *"--overrides"* ]]
}

@test "entrypoint: the agent's NP_API_KEY reaches the np CLI" {
  mkdir -p "$TEST_OUTPUT_DIR/keybin"
  printf '#!/bin/bash\necho "key=${NULLPLATFORM_API_KEY:-unset}"\n' > "$TEST_OUTPUT_DIR/keybin/np"
  chmod +x "$TEST_OUTPUT_DIR/keybin/np"
  export PATH="$TEST_OUTPUT_DIR/keybin:$PATH" NP_API_KEY="agent-key"

  run_entrypoint '{"type":"create","slug":"create-scope","parameters":{"scope_id":7}}'

  assert_contains "$output" "key=agent-key"
}
