terraform {
  required_providers {
    fabric = {
      source = "microsoft/fabric"
    }
    azuread = {
      source = "hashicorp/azuread"
    }
  }
}

resource "azuread_group" "persona" {
  for_each = local.active_personas

  display_name            = "sg-fabric-${local.name_prefix}-${each.key}"
  description             = "${var.description} ${lookup(local.persona_descriptions, each.key, "")}"
  security_enabled        = true
  prevent_duplicate_names = true
  # The deploying identity owns every group it creates, so it needs only Group.Create rather than tenant-wide
  # Group.ReadWrite.All. Product owners co-own the non-PIM groups so they can run membership themselves.
  owners = distinct(concat(
    [data.azuread_client_config.current.object_id],
    contains(local.pim_personas, each.key) ? [] : var.owner_object_ids,
  ))

  # Membership belongs to the product's owners (directly or through an access package), not Terraform.
  # The exceptions are the owners group and PIM groups, managed below.
  lifecycle {
    ignore_changes = [members]
  }
}

data "azuread_client_config" "current" {}

# Permanent owners membership, unless the owners group is under PIM.
resource "azuread_group_member" "owner" {
  for_each = contains(keys(local.active_personas), "owners") && !contains(local.pim_personas, "owners") ? toset(var.owner_object_ids) : toset([])

  group_object_id  = azuread_group.persona["owners"].object_id
  member_object_id = each.value
}

resource "fabric_workspace" "this" {
  for_each = local.workspace_keys

  display_name = "${local.name_prefix}-${each.value.kind}-${each.value.env}"
  description  = "${var.description} ${var.workspaces[each.value.kind]} (${each.value.env})"
  capacity_id  = var.capacities[each.value.env]

  identity = contains(var.workspace_identity_environments, each.value.env) ? { type = "SystemAssigned" } : null
}

resource "fabric_workspace_role_assignment" "persona" {
  for_each = local.role_assignments

  workspace_id = fabric_workspace.this[each.value.workspace].id
  role         = each.value.role
  principal = {
    id   = azuread_group.persona[each.value.persona].object_id
    type = "Group"
  }
}

resource "fabric_workspace_role_assignment" "deployer" {
  for_each = local.deployer_assignments

  workspace_id = fabric_workspace.this[each.key].id
  role         = var.deployer_role
  principal = {
    id   = var.deployer.object_id
    type = "ServicePrincipal"
  }
}

resource "fabric_deployment_pipeline" "this" {
  for_each = var.create_deployment_pipelines && length(local.environments) >= 2 ? var.workspaces : {}

  display_name = "${local.name_prefix}-${each.key}"
  description  = substr("${var.description} ${each.value}", 0, 256)

  stages = [for env in local.environments : {
    display_name = env
    description  = "${local.name_prefix}-${each.key}-${env}"
    is_public    = false
    workspace_id = fabric_workspace.this["${each.key}.${env}"].id
  }]
}

resource "fabric_deployment_pipeline_role_assignment" "owners" {
  for_each = contains(keys(local.active_personas), "owners") ? fabric_deployment_pipeline.this : {}

  deployment_pipeline_id = each.value.id
  role                   = "Admin"
  principal = {
    id   = azuread_group.persona["owners"].object_id
    type = "Group"
  }
}

resource "fabric_deployment_pipeline_role_assignment" "deployer" {
  for_each = var.deployer == null ? {} : fabric_deployment_pipeline.this

  deployment_pipeline_id = each.value.id
  role                   = "Admin"
  principal = {
    id   = var.deployer.object_id
    type = "ServicePrincipal"
  }
}

# New workspaces start empty, so PreferRemote: whatever is already in the branch folder wins.
resource "fabric_workspace_git" "this" {
  for_each = local.git_workspaces

  workspace_id            = fabric_workspace.this[each.key].id
  initialization_strategy = "PreferRemote"

  git_provider_details = {
    git_provider_type = var.git.provider_type
    owner_name        = var.git.provider_type == "GitHub" ? var.git.owner : null
    organization_name = var.git.provider_type == "AzureDevOps" ? var.git.organization : null
    project_name      = var.git.provider_type == "AzureDevOps" ? var.git.project : null
    repository_name   = var.git.repository
    branch_name       = each.value.branch
    directory_name    = "${var.git.directory}/${each.value.kind}"
  }

  git_credentials = {
    source        = "ConfiguredConnection"
    connection_id = var.git.connection_id
  }
}

# --- PIM for Groups ---------------------------------------------------------------------------------------

resource "azuread_group_role_management_policy" "persona" {
  for_each = local.pim_personas

  group_id = azuread_group.persona[each.key].id
  role_id  = "member"

  activation_rules {
    maximum_duration                   = var.pim.max_activation
    require_multifactor_authentication = var.pim.require_mfa
    require_justification              = var.pim.require_justification
    require_approval                   = length(var.pim.approver_object_ids) > 0

    dynamic "approval_stage" {
      for_each = length(var.pim.approver_object_ids) > 0 ? [1] : []
      content {
        dynamic "primary_approver" {
          for_each = var.pim.approver_object_ids
          content {
            object_id = primary_approver.value
            type      = "singleUser"
          }
        }
      }
    }
  }

  # Eligibility expires and has to be renewed; nobody gets permanent active membership through PIM.
  eligible_assignment_rules {
    expiration_required = true
    expire_after        = var.pim.eligibility_duration
  }

  active_assignment_rules {
    expiration_required = true
    expire_after        = "P15D"
  }
}

resource "azuread_privileged_access_group_eligibility_schedule" "persona" {
  for_each = local.pim_eligibilities

  group_id        = azuread_group.persona[each.value.persona].id
  principal_id    = each.value.principal
  assignment_type = "member"
  duration        = var.pim.eligibility_duration
  justification   = "Vended ${local.name_prefix} ${each.value.persona}"

  depends_on = [azuread_group_role_management_policy.persona]
}
