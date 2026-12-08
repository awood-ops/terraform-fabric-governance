# The weekly drift check runs this root, not tenant-settings: it declares no resources, so it needs no
# state and can't change anything, and its outputs carry Microsoft's metadata only. That keeps it safe to
# run in public CI logs. Comparing the tenant's actual values with postures.json is `terraform plan` in
# tenant-settings, which needs remote state and must not run anywhere its output is public.

terraform {
  required_version = ">= 1.9"

  required_providers {
    fabric = {
      source  = "microsoft/fabric"
      version = "~> 1.15"
    }
  }
}

provider "fabric" {}

locals {
  postures = jsondecode(file("${path.module}/../tenant-settings/postures.json"))
}

module "catalogue" {
  source         = "../modules/catalogue"
  known_settings = toset([for name in keys(local.postures) : name if name != "$comment"])
}

output "live_count" {
  value = module.catalogue.live_count
}

output "new_settings" {
  value = module.catalogue.new_settings
}

output "retired_settings" {
  value = module.catalogue.retired_settings
}
