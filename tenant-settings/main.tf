locals {
  postures_file = jsondecode(file("${path.module}/postures.json"))

  # Normalise "off" and { posture = "on", properties = {...} } into one shape.
  postures = {
    for name, p in local.postures_file : name => {
      posture = try(p.posture, p)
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
  # then the setting's tenant persona group, then the catch-all default.
  scope_groups = {
    for name, p in local.postures : name => (
      length(lookup(var.security_groups, name, [])) > 0 ? var.security_groups[name] :
      length(lookup(local.persona_groups_by_setting, name, [])) > 0 ? local.persona_groups_by_setting[name] :
      var.default_scope_group_ids
    ) if p.posture == "on-scoped"
  }

  managed = {
    for name, p in local.postures : name => p
    if contains(["on", "off", "on-scoped"], p.posture) && !contains(var.excluded_settings, name)
  }
}

resource "fabric_tenant_setting" "this" {
  for_each = local.managed

  setting_name = each.key
  enabled      = each.value.posture != "off"

  enabled_security_groups = each.value.posture == "on-scoped" ? [
    for id in local.scope_groups[each.key] : { graph_id = id }
  ] : null

  properties = length(each.value.properties) > 0 ? each.value.properties : null

  # Removing a setting from this config leaves it as it is rather than switching it off.
  delete_behaviour = "NoChange"

  lifecycle {
    precondition {
      condition     = each.value.posture != "on-scoped" || length(local.scope_groups[each.key]) > 0
      error_message = "${each.key} is on-scoped: give its persona a group (create_persona_groups or persona_group_ids), or set security_groups[\"${each.key}\"] or default_scope_group_ids, or it would be enabled for the whole tenant."
    }
    precondition {
      condition     = alltrue([for p in each.value.properties : !startswith(p.value, "<")])
      error_message = "${each.key} still has a placeholder property value: set it in property_values as \"${each.key}.<PropertyName>\"."
    }
  }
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
