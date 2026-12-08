# A governed workspace: Entra groups for each role, the workspace on a capacity, and a domain that owns it.
# The Fabric provider covers all of this natively; the point of the example is the shape (access through
# groups, never named users) rather than anything clever. Needs remote state like any real deployment:
# see docs/remote-state.md.

terraform {
  required_version = ">= 1.9"

  required_providers {
    fabric = {
      source  = "microsoft/fabric"
      version = "~> 1.15"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
    }
  }
}

provider "fabric" {}
provider "azuread" {}

variable "name" {
  description = "Short name used for the workspace, domain and groups, e.g. \"finance\"."
  type        = string
}

variable "capacity_id" {
  description = "ID of the Fabric capacity the workspace runs on."
  type        = string
}

variable "admin_object_ids" {
  description = "Object IDs of the people who own the workspace (added to the admin group)."
  type        = list(string)
  default     = []
}

locals {
  roles = {
    Admin       = "admin"
    Member      = "member"
    Contributor = "contributor"
    Viewer      = "viewer"
  }
}

resource "azuread_group" "role" {
  for_each = local.roles

  display_name     = "sg-fabric-${var.name}-${each.value}"
  security_enabled = true
  members          = each.key == "Admin" ? var.admin_object_ids : []
}

resource "fabric_workspace" "this" {
  display_name = "ws-${var.name}"
  description  = "Managed by Terraform."
  capacity_id  = var.capacity_id
}

resource "fabric_workspace_role_assignment" "role" {
  for_each = local.roles

  workspace_id = fabric_workspace.this.id
  role         = each.key
  principal = {
    id   = azuread_group.role[each.key].object_id
    type = "Group"
  }
}

resource "fabric_domain" "this" {
  display_name = var.name
  description  = "Managed by Terraform."
}

resource "fabric_domain_workspace_assignments" "this" {
  domain_id     = fabric_domain.this.id
  workspace_ids = [fabric_workspace.this.id]
}

resource "fabric_domain_role_assignments" "admins" {
  domain_id = fabric_domain.this.id
  role      = "Admins"
  principals = [{
    id   = azuread_group.role["Admin"].object_id
    type = "Group"
  }]
}

output "workspace_id" {
  value = fabric_workspace.this.id
}

output "domain_id" {
  value = fabric_domain.this.id
}
