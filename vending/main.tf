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
    for domain in distinct([for p in var.products : p.domain if p.domain != null]) : domain => flatten([
      for k, p in var.products : values(module.product[k].workspace_ids) if p.domain == domain
    ])
  }
}

check "products_reference_domains" {
  assert {
    condition     = alltrue([for p in var.products : p.domain == null || contains(keys(var.domains), p.domain)])
    error_message = "A product's domain, when it has one, must be declared in var.domains."
  }
}

# --- Domains ---------------------------------------------------------------------------------------------

resource "azuread_group" "domain_admins" {
  for_each = { for k, d in local.top_domains : k => d if length(d.admin_object_ids) > 0 }

  display_name            = "sg-fabric-domain-${each.key}-admins"
  description             = "Domain admins for ${each.value.display_name}: business owners who manage the domain's description, contributors and delegated settings."
  security_enabled        = true
  prevent_duplicate_names = true
  owners                  = [data.azuread_client_config.current.object_id]
  members                 = each.value.admin_object_ids
}

data "azuread_client_config" "current" {}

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

  # A product's own Git settings, else the shared default with the product in its own folder.
  git = each.value.git != null ? {
    provider_type = each.value.git.provider_type
    connection_id = each.value.git.connection_id
    repository    = each.value.git.repository
    owner         = each.value.git.owner
    organization  = each.value.git.organization
    project       = each.value.git.project
    directory     = each.value.git.directory != null ? each.value.git.directory : ""
    branches      = coalesce(each.value.git.branches, { dev = "main" })
    } : var.git_default != null ? {
    provider_type = var.git_default.provider_type
    connection_id = var.git_default.connection_id
    repository    = var.git_default.repository
    owner         = var.git_default.owner
    organization  = var.git_default.organization
    project       = var.git_default.project
    directory     = "/${each.key}"
    branches      = coalesce(var.git_default.branches, { dev = "main" })
  } : null

  # A product's own PIM settings over the shared default, field by field.
  pim = each.value.pim == null && var.pim_default == null ? null : {
    personas              = coalesce(try(each.value.pim.personas, null), try(var.pim_default.personas, null), ["owners"])
    eligible_members      = coalesce(try(each.value.pim.eligible_members, null), {})
    eligibility_duration  = coalesce(try(each.value.pim.eligibility_duration, null), try(var.pim_default.eligibility_duration, null), "P365D")
    max_activation        = coalesce(try(each.value.pim.max_activation, null), try(var.pim_default.max_activation, null), "PT8H")
    require_mfa           = coalesce(try(each.value.pim.require_mfa, null), try(var.pim_default.require_mfa, null), true)
    require_justification = coalesce(try(each.value.pim.require_justification, null), try(var.pim_default.require_justification, null), true)
    approver_object_ids   = coalesce(try(each.value.pim.approver_object_ids, null), try(var.pim_default.approver_object_ids, null), [])
  }
}
