#!/usr/bin/env bats
# Unit tests for deployment/scripts/network_setup

load ../resources/test_helper

setup() {
  common_setup
  export TOFU_VARIABLES='{"app_name":"my-app"}'
}
teardown() { common_teardown; }

run_network_setup() {
  source "$PROJECT_DIR/scripts/network_setup" >/dev/null
}

@test "network_setup: defaults to the App Service hostname" {
  run_network_setup

  assert_equal "$NETWORK_LAYER" "default_hostname"
  assert_empty "$CUSTOM_DOMAIN"
  assert_equal "$(tofu_variable .enable_custom_domain)" "false"
  assert_equal "$(tofu_variable 'has("dns_zone_name")')" "false"
  assert_equal "$(tofu_variable .app_name)" "my-app"
}

@test "network_setup: azure_dns gives the scope <application>-<scope>.<zone>" {
  set_scope_configuration '{"network":{"azure_network":"azure_dns","azure_dns_zone_name":"apps.example.com","azure_dns_zone_resource_group":"dns-rg"}}'

  run_network_setup

  assert_equal "$CUSTOM_DOMAIN" "automation-development-tools.apps.example.com"
  assert_equal "$(tofu_variable .enable_custom_domain)" "true"
  assert_equal "$(tofu_variable .dns_zone_name)" "apps.example.com"
  assert_equal "$(tofu_variable .dns_zone_resource_group)" "dns-rg"
  assert_equal "$(tofu_variable .custom_subdomain)" "automation-development-tools"
  assert_equal "$(tofu_variable .enable_managed_certificate)" "true"
}

@test "network_setup: the DNS zone falls back to the cloud provider" {
  CONTEXT=$(echo "$CONTEXT" | jq '.providers["cloud-providers"].networking.public_dns_zone_name = "cloud.example.com"')
  set_scope_configuration '{"network":{"azure_network":"azure_dns"}}'

  run_network_setup

  assert_equal "$CUSTOM_DOMAIN" "automation-development-tools.cloud.example.com"
  assert_equal "$(tofu_variable .dns_zone_resource_group)" "test-resource-group"
}

@test "network_setup: azure_dns without a zone fails with the fields to set" {
  CONTEXT=$(echo "$CONTEXT" | jq 'del(.providers["cloud-providers"])')
  set_scope_configuration '{"network":{"azure_network":"azure_dns"}}'

  run bash -c 'source "$PROJECT_DIR/scripts/network_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "network.azure_dns_zone_name"
  assert_contains "$output" "network.azure_dns_zone_resource_group"
}

@test "network_setup: a subdomain longer than a DNS label is shortened, keeping the scope id" {
  CONTEXT=$(echo "$CONTEXT" | jq '.application.slug = "an-application-with-a-really-long-name-for-a-dns-label" | .scope.slug = "and-a-scope-with-a-long-name"')
  set_scope_configuration '{"network":{"azure_network":"azure_dns","azure_dns_zone_name":"apps.example.com","azure_dns_zone_resource_group":"dns-rg"}}'

  run_network_setup

  subdomain=$(tofu_variable .custom_subdomain)
  [ "${#subdomain}" -le 63 ]
  [[ "$subdomain" == *-7 ]]
}

@test "network_setup: the managed certificate can be turned off" {
  set_scope_configuration '{"network":{"azure_network":"azure_dns","azure_dns_zone_name":"apps.example.com","azure_dns_zone_resource_group":"dns-rg","azure_managed_certificate":false}}'

  run_network_setup

  assert_equal "$(tofu_variable .enable_managed_certificate)" "false"
}

@test "network_setup: a subnet enables VNet integration" {
  set_scope_configuration '{"network":{"azure_vnet_integration_subnet_id":"/subnets/apps","azure_vnet_route_all":true}}'

  run_network_setup

  assert_equal "$(tofu_variable .enable_vnet_integration)" "true"
  assert_equal "$(tofu_variable .vnet_integration_subnet_id)" "/subnets/apps"
  assert_equal "$(tofu_variable .vnet_route_all_enabled)" "true"
}

@test "network_setup: no subnet, no VNet integration" {
  run_network_setup

  assert_equal "$(tofu_variable .enable_vnet_integration)" "false"
  assert_equal "$(tofu_variable 'has("vnet_integration_subnet_id")')" "false"
}

@test "network_setup: rejects an unknown network" {
  set_scope_configuration '{"network":{"azure_network":"front_door"}}'

  run bash -c 'source "$PROJECT_DIR/scripts/network_setup"'

  assert_equal "$status" "1"
  assert_contains "$output" "Unknown network.azure_network 'front_door'"
}
