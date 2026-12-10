#!/usr/bin/env bats
# Unit tests for deployment/scripts/docker_setup

load ../resources/test_helper

setup() {
  common_setup
  export TOFU_VARIABLES='{"app_name":"my-app"}'
}
teardown() { common_teardown; }

run_docker_setup() {
  source "$PROJECT_DIR/scripts/docker_setup" >/dev/null
}

@test "docker_setup: splits the asset url into registry and image" {
  run_docker_setup

  assert_equal "$DOCKER_REGISTRY_URL" "https://myregistry.azurecr.io"
  assert_equal "$DOCKER_IMAGE" "tools/automation:v1.0.0"
  assert_equal "$(tofu_variable .docker_registry_url)" "https://myregistry.azurecr.io"
  assert_equal "$(tofu_variable .docker_image)" "tools/automation:v1.0.0"
  assert_equal "$(tofu_variable .app_name)" "my-app"
}

@test "docker_setup: pulls with the assets repository credentials" {
  run_docker_setup

  assert_equal "$(tofu_variable .docker_registry_username)" "test-registry-user"
  assert_equal "$(tofu_variable .docker_registry_password)" "test-registry-password"
  assert_equal "$(tofu_variable .registry_identity_client_id)" ""
}

@test "docker_setup: credentials are not sent to a registry other than the assets repository" {
  CONTEXT=$(echo "$CONTEXT" | jq '.asset.url = "evil.example.com/tools/automation:v1.0.0"')

  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup" && echo "$TOFU_VARIABLES"'

  assert_equal "$status" "0"
  assert_contains "$output" "its credentials are not sent"
  assert_contains "$output" '"docker_registry_url": "https://evil.example.com"'
  assert_contains "$output" '"docker_registry_username": ""'
  assert_contains "$output" '"docker_registry_password": ""'
}

@test "docker_setup: credentials without a configured registry server are not sent" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.providers["assets-repository"].setup.server)')

  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup" && echo "$TOFU_VARIABLES"'

  assert_equal "$status" "0"
  assert_contains "$output" '"docker_registry_username": ""'
}

@test "docker_setup: never prints the registry password" {
  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup"'

  assert_equal "$status" "0"
  [[ "$output" != *"test-registry-password"* ]]
}

@test "docker_setup: without credentials the image is treated as public" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.providers["assets-repository"])')

  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup" && echo "$TOFU_VARIABLES"'

  assert_equal "$status" "0"
  assert_contains "$output" "registry_auth=none"
  assert_contains "$output" '"docker_registry_username": ""'
}

@test "docker_setup: a release listens on 8080 unless configured" {
  run_docker_setup
  assert_equal "$(tofu_variable .container_port)" "8080"

  set_scope_configuration '{"runtime":{"container_port":3000}}'
  run_docker_setup
  assert_equal "$(tofu_variable .container_port)" "3000"
}

@test "docker_setup: managed identity replaces the credentials" {
  set_scope_configuration '{"registry":{"azure_registry_auth":"managed_identity","azure_registry_identity_id":"/id/pull","azure_registry_identity_client_id":"client-123"}}'

  run_docker_setup

  assert_equal "$(tofu_variable .registry_identity_id)" "/id/pull"
  assert_equal "$(tofu_variable .registry_identity_client_id)" "client-123"
  assert_equal "$(tofu_variable .docker_registry_username)" ""
  assert_equal "$(tofu_variable .docker_registry_password)" ""
}

@test "docker_setup: managed identity without the identity fails" {
  set_scope_configuration '{"registry":{"azure_registry_auth":"managed_identity"}}'

  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "registry.azure_registry_identity_id"
  assert_contains "$output" "AcrPull"
}

@test "docker_setup: rejects an unknown registry authentication" {
  set_scope_configuration '{"registry":{"azure_registry_auth":"token"}}'

  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "must be 'credentials' or 'managed_identity', got 'token'"
}

@test "docker_setup: a deployment without an image fails with the fix" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.asset)')

  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "The deployment has no container image"
  assert_contains "$output" "np asset push --type docker-image"
}

@test "docker_setup: placeholder needs no asset, no credentials and no port" {
  export IMAGE_SOURCE=placeholder
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.asset)')

  run_docker_setup

  assert_equal "$(tofu_variable .docker_registry_url)" "https://mcr.microsoft.com"
  assert_equal "$(tofu_variable .docker_image)" "appsvc/staticsite:latest"
  assert_equal "$(tofu_variable .docker_registry_username)" ""
  assert_equal "$(tofu_variable .container_port)" "null"
}

@test "docker_setup: rejects an unknown image source" {
  export IMAGE_SOURCE=latest

  run bash -c 'source "$PROJECT_DIR/scripts/docker_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "Unknown IMAGE_SOURCE 'latest'"
}
