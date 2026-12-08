# Compares the tenant's live list of settings with the settings this repo knows about.
#
# Only Microsoft's metadata leaves this module (names, titles, groups, whether a setting can be scoped).
# The data source also returns the tenant's own values and group IDs; nothing here outputs them, so the
# drift check can run in public CI logs without exposing the tenant's configuration.

terraform {
  required_providers {
    fabric = {
      source = "microsoft/fabric"
    }
  }
}

variable "known_settings" {
  description = "Every setting name the posture file lists, managed or not."
  type        = set(string)
}

data "fabric_tenant_settings" "live" {}

locals {
  live_by_name = { for s in data.fabric_tenant_settings.live.values : s.setting_name => s }
  live_names   = toset(keys(local.live_by_name))

  new_names     = sort(tolist(setsubtract(local.live_names, var.known_settings)))
  retired_names = sort(tolist(setsubtract(var.known_settings, local.live_names)))
}

output "live_count" {
  description = "How many settings the tenant exposes."
  value       = length(local.live_names)
}

output "new_settings" {
  description = "Settings the tenant exposes that the posture file doesn't list, with Microsoft's metadata only."
  value = [for name in local.new_names : {
    setting_name                = name
    title                       = local.live_by_name[name].title
    tenant_setting_group        = local.live_by_name[name].tenant_setting_group
    can_specify_security_groups = local.live_by_name[name].can_specify_security_groups
  }]
}

output "retired_settings" {
  description = "Settings the posture file lists that the tenant no longer exposes."
  value       = local.retired_names
}
