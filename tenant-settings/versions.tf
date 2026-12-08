terraform {
  required_version = ">= 1.9"

  required_providers {
    fabric = {
      source  = "microsoft/fabric"
      version = "~> 1.15"
    }
  }
}

# Authentication comes from the environment, so the same code runs locally and in CI:
#   locally: az login, then FABRIC_USE_CLI=true
#   CI:      FABRIC_USE_OIDC=true, FABRIC_TENANT_ID, FABRIC_CLIENT_ID (see the README)
provider "fabric" {}
