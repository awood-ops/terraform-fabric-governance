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

# fabric_domain_workspace_assignments is a preview resource.
provider "fabric" {
  preview = true
}

# Creates groups: needs Group.ReadWrite.All (or Groups Administrator).
provider "azuread" {}

# Needs remote state like any real deployment: see docs/remote-state.md, and backend.tf in
# tenant-settings for the block to copy (with its own key, e.g. "fabric/vending.tfstate").
