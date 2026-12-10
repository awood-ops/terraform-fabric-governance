locals {
  # Default persona matrix. The principles, from Microsoft's Fabric guidance:
  #   - access goes to groups, never named people
  #   - Admin is for the few who manage settings and access, in every environment
  #   - nobody authors in prod: content reaches test and prod through the deployer, not by hand
  #   - development identities get no production access by default
  #   - consumers get Viewer on consumption content only, never Contributor or Member, which would give
  #     them broad data access that OneLake security can't narrow
  default_persona_roles = {
    owners = {
      "data.dev"    = "Admin", "data.test" = "Admin", "data.prod" = "Admin"
      "reports.dev" = "Admin", "reports.test" = "Admin", "reports.prod" = "Admin"
    }
    engineers = {
      "data.dev"    = "Contributor"
      "data.test"   = "Viewer"
      "reports.dev" = "Viewer"
    }
    analysts = {
      "reports.dev"  = "Contributor"
      "reports.test" = "Viewer"
      "data.dev"     = "Viewer"
    }
    testers = {
      "reports.test" = "Viewer"
    }
    consumers = {
      "reports.prod" = "Viewer"
    }
  }

  persona_descriptions = {
    owners    = "Accountable owners. Admin on every workspace; manage settings and access. Keep it small and prefer PIM for elevation."
    engineers = "Build ingestion and transformation in dev; read-only in test; no prod access."
    analysts  = "Build semantic models and reports in dev; read-only in test; no prod access."
    testers   = "Review content in test before it is promoted."
    consumers = "Read production reports."
  }

  persona_roles = var.persona_roles != null ? var.persona_roles : local.default_persona_roles

  environments = [for e in var.environment_order : e if contains(keys(var.capacities), e)]

  workspace_keys = {
    for pair in setproduct(keys(var.workspaces), local.environments) : "${pair[0]}.${pair[1]}" => {
      kind = pair[0]
      env  = pair[1]
    }
  }

  # Only personas with at least one assignment to a workspace that exists get a group.
  active_personas = {
    for persona, roles in local.persona_roles : persona => {
      for ws, role in roles : ws => role if contains(keys(local.workspace_keys), ws)
    } if length([for ws in keys(roles) : ws if contains(keys(local.workspace_keys), ws)]) > 0
  }

  role_assignments = merge([
    for persona, roles in local.active_personas : {
      for ws, role in roles : "${persona}/${ws}" => { persona = persona, workspace = ws, role = role }
    }
  ]...)

  deployer_assignments = var.deployer == null ? {} : {
    for ws, w in local.workspace_keys : ws => w if w.env != local.environments[0]
  }

  name_prefix = var.domain == null ? var.product : "${var.domain}-${var.product}"
}

locals {
  git_workspaces = var.git == null ? {} : {
    for ws, w in local.workspace_keys : ws => merge(w, { branch = var.git.branches[w.env] })
    if contains(keys(var.git.branches), w.env)
  }
}

locals {
  pim_personas = var.pim == null ? toset([]) : toset([for p in var.pim.personas : p if contains(keys(local.active_personas), p)])

  # persona => eligible principals. The owners persona defaults to the accountable owners.
  pim_eligible = {
    for p in local.pim_personas : p => lookup(var.pim.eligible_members, p, p == "owners" ? var.owner_object_ids : [])
  }

  pim_eligibilities = merge([
    for p, ids in local.pim_eligible : { for id in ids : "${p}/${id}" => { persona = p, principal = id } }
  ]...)
}
