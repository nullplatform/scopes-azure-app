# =============================================================================
# AUTOSCALING
# =============================================================================

# Always present, because it is what sets the instance count: with autoscaling
# off the profile has no rules and pins the count to instance_count.
resource "azurerm_monitor_autoscale_setting" "main" {
  name                = "${var.app_name}-autoscale"
  resource_group_name = var.resource_group_name
  location            = var.location
  target_resource_id  = azurerm_service_plan.main.id

  tags = local.common_tags

  # ---------------------------------------------------------------------------
  # DEFAULT PROFILE
  # ---------------------------------------------------------------------------
  profile {
    name = "default"

    capacity {
      default = local.capacity_default
      minimum = local.capacity_minimum
      maximum = local.capacity_maximum
    }

    dynamic "rule" {
      for_each = local.autoscale_rules
      content {
        metric_trigger {
          metric_name        = rule.value.metric
          metric_resource_id = azurerm_service_plan.main.id
          time_grain         = "PT1M"
          statistic          = "Average"
          time_window        = rule.value.window
          time_aggregation   = "Average"
          operator           = rule.value.operator
          threshold          = rule.value.threshold
        }

        scale_action {
          direction = rule.value.direction
          type      = "ChangeCount"
          value     = "1"
          cooldown  = rule.value.cooldown
        }
      }
    }
  }

  # ---------------------------------------------------------------------------
  # NOTIFICATIONS
  # ---------------------------------------------------------------------------
  dynamic "notification" {
    for_each = length(var.autoscale_notification_emails) > 0 ? [1] : []
    content {
      email {
        send_to_subscription_administrator    = false
        send_to_subscription_co_administrator = false
        custom_emails                         = var.autoscale_notification_emails
      }
    }
  }
}

locals {
  cpu_autoscale_rules = [
    { metric = "CpuPercentage", operator = "GreaterThan", threshold = var.cpu_scale_out_threshold, window = "PT5M", direction = "Increase", cooldown = var.scale_out_cooldown },
    { metric = "CpuPercentage", operator = "LessThan", threshold = var.cpu_scale_in_threshold, window = "PT10M", direction = "Decrease", cooldown = var.scale_in_cooldown },
  ]

  memory_autoscale_rules = [
    { metric = "MemoryPercentage", operator = "GreaterThan", threshold = var.memory_scale_out_threshold, window = "PT5M", direction = "Increase", cooldown = var.scale_out_cooldown },
    { metric = "MemoryPercentage", operator = "LessThan", threshold = var.memory_scale_in_threshold, window = "PT10M", direction = "Decrease", cooldown = var.scale_in_cooldown },
  ]

  autoscale_rules = !var.enable_autoscaling ? [] : concat(
    local.cpu_autoscale_rules,
    var.enable_memory_autoscaling ? local.memory_autoscale_rules : []
  )
}
