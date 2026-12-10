locals {
  postures_file = jsondecode(file("${path.module}/postures.json"))

  # Normalise "off" and { posture = "on", properties = {...}, parent = "..." } into one shape.
  postures = {
    for name, p in local.postures_file : name => {
      posture = try(p.posture, p)
      parent  = try(p.parent, null)
      properties = [
        for prop_name, prop in try(p.properties, {}) : {
          name  = prop_name
          type  = prop.type
          value = lookup(var.property_values, "${name}.${prop_name}", prop.value)
        }
      ]
    } if name != "$comment"
  }

  # Which groups an on-scoped setting is granted to, most specific first: an explicit per-setting list,
  # then the setting's tenant persona group(s), then the catch-all default.
  scope_groups = {
    for name, p in local.postures : name => (
      length(lookup(var.security_groups, name, [])) > 0 ? var.security_groups[name] :
      length(lookup(local.persona_groups_by_setting, name, [])) > 0 ? local.persona_groups_by_setting[name] :
      var.default_scope_group_ids
    ) if p.posture == "on-scoped"
  }

  # An on-scoped setting with no group yet stays off. It never falls back to the whole organisation. The two
  # admin API settings are the exception: a precondition fails the plan instead (see below).
  unscoped = toset([for name, groups in local.scope_groups : name if length(groups) == 0])

  candidates = {
    for name, p in local.postures : name => merge(p, {
      enabled = p.posture == "on" || (p.posture == "on-scoped" && !contains(local.unscoped, name))
    })
    if contains(["on", "off", "on-scoped"], p.posture) && !contains(var.excluded_settings, name)
  }

  # Fabric rejects an update to a child while its parent is off (DependentTenantSettingUpdateBlocked), even
  # to switch the child off. So a child is only managed when its parent is managed and on, and it applies
  # after the parents. With the parent off, Fabric treats the child as off anyway.
  managed = {
    for name, p in local.candidates : name => p
    if p.parent == null || try(local.candidates[p.parent].enabled, false)
  }
  blocked_children = sort([for name, p in local.candidates : name if !contains(keys(local.managed), name)])
}

resource "fabric_tenant_setting" "this" {
  for_each = { for name, p in local.managed : name => p if p.parent == null }

  setting_name = each.key
  enabled      = each.value.enabled

  enabled_security_groups = each.value.posture == "on-scoped" && each.value.enabled ? [
    for id in local.scope_groups[each.key] : { graph_id = id }
  ] : null

  properties = length(each.value.properties) > 0 ? each.value.properties : null

  # Removing a setting from this config leaves it as it is rather than switching it off.
  delete_behaviour = "NoChange"

  lifecycle {
    # Holding these off would lock out this apply's own identity and the drift check, so they fail instead.
    precondition {
      condition     = !contains(["AllowServicePrincipalsUseReadAdminAPIs", "AllowServicePrincipalsUseWriteAdminAPIs"], each.key) || each.value.enabled
      error_message = "${each.key} has no group: give the sp-admin-read and sp-admin-write personas their groups. Switching it off would lock out this apply's own identity and the drift check."
    }
    precondition {
      condition     = alltrue([for p in each.value.properties : !startswith(p.value, "<")])
      error_message = "${each.key} still has a placeholder property value: set it in property_values as \"${each.key}.<PropertyName>\"."
    }
  }
}

# Settings with a parent, applied once every parent is done. One level is enough: no parent is itself a child.
resource "fabric_tenant_setting" "dependent" {
  for_each = { for name, p in local.managed : name => p if p.parent != null }

  setting_name = each.key
  enabled      = each.value.enabled

  enabled_security_groups = each.value.posture == "on-scoped" && each.value.enabled ? [
    for id in local.scope_groups[each.key] : { graph_id = id }
  ] : null

  properties = length(each.value.properties) > 0 ? each.value.properties : null

  delete_behaviour = "NoChange"

  depends_on = [fabric_tenant_setting.this]
}

# Children that were managed in fabric_tenant_setting.this before parents were modelled.
moved {
  from = fabric_tenant_setting.this["EimInformationProtectionDataSourceInheritanceSetting"]
  to   = fabric_tenant_setting.dependent["EimInformationProtectionDataSourceInheritanceSetting"]
}
moved {
  from = fabric_tenant_setting.this["EimInformationProtectionDownstreamInheritanceSetting"]
  to   = fabric_tenant_setting.dependent["EimInformationProtectionDownstreamInheritanceSetting"]
}
moved {
  from = fabric_tenant_setting.this["EimInformationProtectionWorkspaceAdminsOverrideAutomaticLabelsSetting"]
  to   = fabric_tenant_setting.dependent["EimInformationProtectionWorkspaceAdminsOverrideAutomaticLabelsSetting"]
}
moved {
  from = fabric_tenant_setting.this["EimInformationProtectionDefaultLabelDomainSetting"]
  to   = fabric_tenant_setting.dependent["EimInformationProtectionDefaultLabelDomainSetting"]
}
moved {
  from = fabric_tenant_setting.this["BlockProtectedLabelSharingToEntireOrg"]
  to   = fabric_tenant_setting.dependent["BlockProtectedLabelSharingToEntireOrg"]
}

module "catalogue" {
  source         = "../modules/catalogue"
  known_settings = toset(keys(local.postures))
}

# Warns on plan when Microsoft has added or retired settings since postures.json was last updated.
check "settings_catalogue" {
  assert {
    condition     = length(module.catalogue.new_settings) == 0 && length(module.catalogue.retired_settings) == 0
    error_message = "Tenant settings changed upstream: new ${jsonencode(module.catalogue.new_settings[*].setting_name)}, retired ${jsonencode(module.catalogue.retired_settings)}. Update postures.json."
  }
}

# Warns rather than fails, so a deploy can go ahead while persona groups are still being filled.
check "scoped_settings_have_groups" {
  assert {
    condition     = length(local.unscoped) == 0
    error_message = "On-scoped settings with no group, held off until one is given: ${jsonencode(sort(tolist(local.unscoped)))}. Any that are on for everyone today will be switched off for everyone."
  }
}
