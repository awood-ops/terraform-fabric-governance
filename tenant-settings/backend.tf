# State holds every managed setting's value and the group IDs it's scoped to, so it belongs in a private,
# access-controlled store, never in this repo or a CI artifact. Remote state isn't set up yet; see
# docs/remote-state.md, then uncomment and fill in:
#
# terraform {
#   backend "azurerm" {
#     resource_group_name  = "<rg>"
#     storage_account_name = "<storage account>"
#     container_name       = "tfstate"
#     key                  = "fabric/tenant-settings.tfstate"
#     use_oidc             = true
#     use_azuread_auth     = true
#   }
# }
