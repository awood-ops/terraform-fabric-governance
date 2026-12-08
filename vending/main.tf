locals {
  top_domains = { for k, d in var.domains : k => d if d.parent == null }
  sub_domains = { for k, d in var.domains : k => d if d.parent != null }

  domain_ids = merge(
    { for k, d in fabric_domain.top : k => d.id },
    { for k, d in fabric_domain.sub : k => d.id },
  )

  # All of a domain's workspaces in one list: the assignment resource is per domain, so products in the
  # same domain must share it rather than each owning one.
  workspaces_by_domain = {
    for domain in distinct([for p in var.products : p.domain]) : domain => flatten([
      for k, p in var.products : values(module.product[k].workspace_ids) if p.domain == domain
    ])
  }
}

check "products_reference_domains" {
  assert {
    condition     = alltrue([for p in var.products : contains(keys(var.domains), p.domain)])
    error_message = "Every product's domain must be declared in var.domains."
  }
}

# --- Domains ---------------------------------------------------------------------------------------------

resource "azuread_group" "domain_admins" {
  for_each = { for k, d in local.top_domains : k => d if length(d.admin_object_ids) > 0 }

  display_name            = "sg-fabric-domain-${each.key}-admins"
  description             = "Domain admins for ${each.value.display_name}: business owners who manage the domain's description, contributors and delegated settings."
  security_enabled        = true
  prevent_duplicate_names = true
  members                 = each.value.admin_object_ids
}

resource "fabric_domain" "top" {
  for_each = local.top_domains

  display_name = each.value.display_name
  description  = each.value.description
}

resource "fabric_domain" "sub" {
  for_each = local.sub_domains

  display_name     = each.value.display_name
  description      = each.value.description
  parent_domain_id = fabric_domain.top[each.value.parent].id
}

resource "fabric_domain_role_assignments" "admins" {
  for_each = azuread_group.domain_admins

  domain_id = fabric_domain.top[each.key].id
  role      = "Admins"
  principals = [{
    id   = each.value.object_id
    type = "Group"
  }]
}

resource "fabric_domain_workspace_assignments" "this" {
  for_each = local.workspaces_by_domain

  domain_id     = local.domain_ids[each.key]
  workspace_ids = each.value
}

# --- Products --------------------------------------------------------------------------------------------

module "product" {
  source   = "../modules/fabric-vend"
  for_each = var.products

  domain           = each.value.domain
  product          = each.value.product
  description      = each.value.description
  owner_object_ids = each.value.owner_object_ids
  capacities       = var.capacities

  workspaces                      = each.value.workspaces != null ? each.value.workspaces : { data = "Lakehouses, warehouses, pipelines and notebooks.", reports = "Semantic models and reports for consumers." }
  persona_roles                   = each.value.persona_roles
  create_deployment_pipelines     = each.value.pipelines
  workspace_identity_environments = each.value.identity_for_envs
  deployer                        = var.deployer_object_id == null ? null : { object_id = var.deployer_object_id }
}
