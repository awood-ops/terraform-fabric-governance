# Plans tenant-settings against mocked providers: no credentials, never touches a tenant.
# Checks the parts that are easy to break: parents before children, and on-scoped settings with no group.

mock_provider "fabric" {}
mock_provider "azuread" {}

override_module {
  target  = module.catalogue
  outputs = { live_count = 187, new_settings = [], retired_settings = [] }
}

variables {
  persona_group_ids = {
    sp-admin-read  = "11111111-1111-1111-1111-111111111111"
    sp-admin-write = "22222222-2222-2222-2222-222222222222"
  }
  property_values = {
    "EmailSecurityGroupsOnOutage.EmailList"                 = "x@example.com"
    "TenantSettingPublishGetHelpInfo.TrainingDocumentation" = "https://a"
    "TenantSettingPublishGetHelpInfo.DiscussionForum"       = "https://a"
    "TenantSettingPublishGetHelpInfo.LicensingRequests"     = "https://a"
    "TenantSettingPublishGetHelpInfo.HelpDesk"              = "https://a"
  }
}

run "no_human_groups" {
  command         = plan
  expect_failures = [check.scoped_settings_have_groups]
  assert {
    condition     = toset(keys(fabric_tenant_setting.dependent)) == toset(["EimInformationProtectionDataSourceInheritanceSetting", "EimInformationProtectionDownstreamInheritanceSetting", "EimInformationProtectionWorkspaceAdminsOverrideAutomaticLabelsSetting", "EimInformationProtectionDefaultLabelDomainSetting", "BlockProtectedLabelSharingToEntireOrg"])
    error_message = "dependent set wrong: ${jsonencode(keys(fabric_tenant_setting.dependent))}"
  }
  assert {
    condition     = jsonencode(output.children_waiting_on_parent) == jsonencode(["AdminApisIncludeExpressions", "EmailSubscriptionsToExternalUsers", "PreppedForCopilotContentDiscovery"])
    error_message = "blocked: ${jsonencode(output.children_waiting_on_parent)}"
  }
  assert {
    condition     = fabric_tenant_setting.this["CreateAppWorkspaces"].enabled == false
    error_message = "unscoped should be off"
  }
  assert {
    condition     = length(output.held_off_no_group) == 20
    error_message = "held off: ${length(output.held_off_no_group)}"
  }
  assert {
    condition     = output.managed_settings == 179 + 3 - 3
    error_message = "managed: ${output.managed_settings}"
  }
  assert {
    condition     = fabric_tenant_setting.this["WorkspaceBlockOutboundAccess"].enabled
    error_message = "networking"
  }
}

run "with_groups" {
  command         = plan
  expect_failures = [check.scoped_settings_have_groups]
  variables {
    persona_group_ids = {
      sp-admin-read   = "11111111-1111-1111-1111-111111111111"
      sp-admin-write  = "22222222-2222-2222-2222-222222222222"
      fabric-builders = "33333333-3333-3333-3333-333333333333"
    }
  }
  assert {
    condition     = toset([for g in fabric_tenant_setting.this["AllowServicePrincipalsUseReadAdminAPIs"].enabled_security_groups : g.graph_id]) == toset(["11111111-1111-1111-1111-111111111111", "22222222-2222-2222-2222-222222222222"])
    error_message = "read admin groups wrong"
  }
  assert {
    condition     = fabric_tenant_setting.this["CreateAppWorkspaces"].enabled && length(fabric_tenant_setting.this["CreateAppWorkspaces"].enabled_security_groups) == 1
    error_message = "builders"
  }
}

run "excluded_parent" {
  command         = plan
  expect_failures = [check.scoped_settings_have_groups]
  variables {
    excluded_settings = ["EimInformationProtectionEdit"]
  }
  assert {
    condition     = length(fabric_tenant_setting.dependent) == 0
    error_message = "children should drop with parent excluded"
  }
}

run "admin_api_without_group_fails" {
  command = plan
  variables {
    persona_group_ids = {}
  }
  expect_failures = [fabric_tenant_setting.this["AllowServicePrincipalsUseWriteAdminAPIs"], fabric_tenant_setting.this["AllowServicePrincipalsUseReadAdminAPIs"], check.scoped_settings_have_groups]
}

run "placeholder_property_fails" {
  command = plan
  variables {
    property_values = {}
  }
  expect_failures = [
    fabric_tenant_setting.this["EmailSecurityGroupsOnOutage"],
    fabric_tenant_setting.this["TenantSettingPublishGetHelpInfo"],
    check.scoped_settings_have_groups,
  ]
}

run "excluded_setting_left_alone" {
  command         = plan
  expect_failures = [check.scoped_settings_have_groups]
  variables {
    excluded_settings = ["PublishToWeb"]
  }
  assert {
    condition     = !contains(keys(fabric_tenant_setting.this), "PublishToWeb") && contains(output.unmanaged_settings, "PublishToWeb")
    error_message = "PublishToWeb should be unmanaged"
  }
}

# Security: with every persona filled, the admin API settings reach only the service principal groups.
run "admin_apis_only_for_service_principals" {
  command = plan
  variables {
    persona_group_ids = {
      fabric-builders  = "a0000000-0000-0000-0000-000000000001"
      report-authors   = "a0000000-0000-0000-0000-000000000002"
      data-exporters   = "a0000000-0000-0000-0000-000000000003"
      content-stewards = "a0000000-0000-0000-0000-000000000004"
      ai-users         = "a0000000-0000-0000-0000-000000000005"
      sp-admin-read    = "b0000000-0000-0000-0000-000000000001"
      sp-admin-write   = "b0000000-0000-0000-0000-000000000002"
      sp-automation    = "b0000000-0000-0000-0000-000000000003"
    }
  }
  assert {
    condition     = toset([for g in fabric_tenant_setting.this["AllowServicePrincipalsUseWriteAdminAPIs"].enabled_security_groups : g.graph_id]) == toset(["b0000000-0000-0000-0000-000000000002"])
    error_message = "admin write must be granted to sp-admin-write only"
  }
  assert {
    condition     = toset([for g in fabric_tenant_setting.this["AllowServicePrincipalsUseReadAdminAPIs"].enabled_security_groups : g.graph_id]) == toset(["b0000000-0000-0000-0000-000000000001", "b0000000-0000-0000-0000-000000000002"])
    error_message = "admin read must be granted to sp-admin-read and sp-admin-write only"
  }
  assert {
    condition = alltrue([
      for s in ["ServicePrincipalAccessGlobalAPIs", "ServicePrincipalAccessPermissionAPIs"] :
      toset([for g in fabric_tenant_setting.this[s].enabled_security_groups : g.graph_id]) == toset(["b0000000-0000-0000-0000-000000000003"])
    ])
    error_message = "service principal API settings must be granted to sp-automation only"
  }
  assert {
    condition     = length(output.held_off_no_group) == 0
    error_message = "with every persona filled, nothing should be held off"
  }
}
