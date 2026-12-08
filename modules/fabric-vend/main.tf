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
  owners                  = var.owner_object_ids

  # Membership belongs to the product's owners (directly or through an access package), not Terraform.
  # The one exception is the owners group itself, managed below.
  lifecycle {
    ignore_changes = [members]
  }
}

resource "azuread_group_member" "owner" {
  for_each = contains(keys(local.active_personas), "owners") ? toset(var.owner_object_ids) : toset([])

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
