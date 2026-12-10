# Tenant personas: a handful of named groups that the on-scoped settings are granted to, instead of one
# group per setting (which reaches 18 or more groups, each needing an owner). Five persona groups answer
# "what kind of person should be able to do this across the tenant?", and three service principal groups
# hold the API settings. Every on-scoped setting in postures.json belongs to at least one (checked below).
#
# Tenant settings accept security groups (including mail-enabled ones), not Microsoft 365 or dynamic
# groups. Keep membership direct: nesting product groups inside these isn't relied on anywhere here.

locals {
  tenant_personas = {
    fabric-builders = {
      description = "People who build in Fabric: create items and workspaces, sync with Git, connect workspaces to Log Analytics, use Power BI Desktop for Apps."
      settings = [
        "FabricGAWorkloads", "CreateAppWorkspaces", "GitIntegrationTenantSwitch", "LogAnalyticsAttachForWorkspaceAdmins",
        "LyraDesktopTenantSwitch",
      ]
    }
    report-authors = {
      description = "People who author reports: SDK custom visuals and the Power BI add-in for PowerPoint."
      settings    = ["CustomVisualsTenant", "StorytellingTenant"]
    }
    data-exporters = {
      description = "People allowed to take data out of Fabric: file exports and Excel live connections."
      settings = [
        "ExportToExcelSetting", "ExportToCsv", "ExportToWord", "ExportToImage", "ExportToMHTML", "ExportToXML",
        "LiveConnection",
      ]
    }
    content-stewards = {
      description = "Data stewards who certify content, endorse master data and publish apps to the entire organisation."
      settings    = ["CertifyDatasets", "AllowEndorsementMasterDataSwitch", "PublishContentPack"]
    }
    ai-users = {
      description = "People who can use Copilot and other Azure OpenAI-powered experiences."
      settings    = ["EnableAOAI"]
    }
    sp-admin-read = {
      description = "Service principals that read the admin APIs (inventory, the weekly drift check). No humans."
      settings    = ["AllowServicePrincipalsUseReadAdminAPIs"]
    }
    sp-admin-write = {
      description = "The service principal that applies tenant settings. Full admin write, so one identity and no humans."
      # Read as well: listing settings before an update is a read-only admin API call (InsufficientScopes otherwise).
      settings = ["AllowServicePrincipalsUseWriteAdminAPIs", "AllowServicePrincipalsUseReadAdminAPIs"]
    }
    sp-automation = {
      description = "Deployment and vending service principals: create workspaces, connections and pipelines, and call the public APIs."
      settings    = ["ServicePrincipalAccessGlobalAPIs", "ServicePrincipalAccessPermissionAPIs"]
    }
  }

  # Created groups, plus any existing ones passed in (an existing group wins).
  persona_group_ids = merge(
    { for p, g in azuread_group.tenant_persona : p => g.object_id },
    var.persona_group_ids,
  )

  # setting name => group IDs of every persona that lists it
  persona_settings = toset(flatten([for def in local.tenant_personas : def.settings]))
  persona_groups_by_setting = {
    for s in local.persona_settings : s => [
      for p, def in local.tenant_personas : local.persona_group_ids[p]
      if contains(def.settings, s) && contains(keys(local.persona_group_ids), p)
    ]
  }

  on_scoped_settings = toset([for name, p in local.postures : name if p.posture == "on-scoped"])
}

variable "create_persona_groups" {
  description = "Create an Entra security group for each tenant persona (sg-fabric-tenant-<persona>). Personas listed in persona_group_ids use that existing group instead."
  type        = bool
  default     = false
}

variable "persona_group_ids" {
  description = "Existing Entra security group object IDs to use for tenant personas, keyed by persona name."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for p in keys(var.persona_group_ids) : contains(keys(local.tenant_personas), p)])
    error_message = "Unknown persona. Valid: fabric-builders, report-authors, data-exporters, content-stewards, ai-users, sp-admin-read, sp-admin-write, sp-automation."
  }
}

resource "azuread_group" "tenant_persona" {
  for_each = var.create_persona_groups ? { for p, def in local.tenant_personas : p => def if !contains(keys(var.persona_group_ids), p) } : {}

  display_name            = "sg-fabric-tenant-${each.key}"
  description             = each.value.description
  security_enabled        = true
  prevent_duplicate_names = true

  # Owning its groups means the deploying identity needs only Group.Create, not Group.ReadWrite.All.
  owners = [data.azuread_client_config.current.object_id]
}

data "azuread_client_config" "current" {}

# Every on-scoped setting needs a persona, and a persona may only list on-scoped settings, so the mapping
# can't silently drift from postures.json when a setting is reclassified.
check "persona_mapping" {
  assert {
    condition     = length(setsubtract(local.on_scoped_settings, local.persona_settings)) == 0
    error_message = "On-scoped settings with no persona: ${jsonencode(setsubtract(local.on_scoped_settings, local.persona_settings))}. Add them to a persona in personas.tf, or they stay off."
  }
  assert {
    condition     = length(setsubtract(local.persona_settings, local.on_scoped_settings)) == 0
    error_message = "Personas list settings that aren't on-scoped in postures.json: ${jsonencode(setsubtract(local.persona_settings, local.on_scoped_settings))}."
  }
}

output "tenant_persona_groups" {
  description = "Tenant persona => Entra group object ID."
  value       = local.persona_group_ids
}
