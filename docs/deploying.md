# Deploying tenant settings

Notes from running `tenant-settings/` end to end: bootstrap, a PR plan, the persona groups, apply, and a
clean re-plan. Read this before the first apply, especially on a tenant that's already in use.

## Before the first apply

- **Both admin API settings for the apply identity.** It needs *Service principals can access admin APIs
  used for updates* **and** *Service principals can access read-only admin APIs*: the provider lists the
  settings before updating one, which is a read-only admin API call, and without it the apply fails with
  `InsufficientScopes`. The `sp-admin-write` persona is granted both settings for that reason, so the
  apply keeps its own read access.
- **Allow about 15 minutes after changing either admin API setting.** Changes take up to that long to reach
  the API, so a bootstrap that grants access and immediately plans can fail for no visible reason.
- **Fill the persona groups first.** An on-scoped setting with no group stays off rather than falling back
  to the whole organisation (the `scoped_settings_have_groups` check lists them). But if that setting is on
  for everyone today, holding it off takes it away from everyone. Populate the groups, then apply. The two
  admin API settings are the exception: with no group they fail the plan, because holding them off would
  lock out the apply and the drift check.
- **Published Purview sensitivity labels** for `EimInformationProtectionEdit`. Without them the update
  returns `Unauthorized`. That's a missing prerequisite, not a permissions problem. Until the labels exist,
  put it in `excluded_settings`; its five children drop out with it (see below).
- **A mail-enabled security group** for `EmailSecurityGroupsOnOutage.EmailList`. A user mailbox returns
  `BadRequest`.

## Settings that depend on others

Fabric rejects an update to some settings while another one is off, with
`DependentTenantSettingUpdateBlocked`. That applies even when the update is switching the child off, and
the error doesn't say which parent is the problem. `postures.json` records the parent:

| Child | Parent | Status |
| --- | --- | --- |
| `EmailSubscriptionsToExternalUsers` | `EmailSubscriptionsToB2BUsers` | Confirmed (not `EmailSubscriptionTenant`) |
| `EimInformationProtectionDataSourceInheritanceSetting` | `EimInformationProtectionEdit` | Confirmed |
| `EimInformationProtectionDownstreamInheritanceSetting` | `EimInformationProtectionEdit` | Confirmed |
| `EimInformationProtectionWorkspaceAdminsOverrideAutomaticLabelsSetting` | `EimInformationProtectionEdit` | Confirmed |
| `EimInformationProtectionDefaultLabelDomainSetting` | `EimInformationProtectionEdit` | Confirmed |
| `BlockProtectedLabelSharingToEntireOrg` | `EimInformationProtectionEdit` | Confirmed |
| `AdminApisIncludeExpressions` | `AdminApisIncludeDetailedMetadata` | Inferred |
| `PreppedForCopilotContentDiscovery` | `ImmersiveTenantAdminSwitch` | Inferred |

Children are managed in `fabric_tenant_setting.dependent`, which applies after every other setting. A
child is only managed while its parent is managed and on; otherwise it's left alone and listed in the
`children_waiting_on_parent` output. With the parent off, Fabric treats the child as off anyway. With the
baseline as it stands, that's the external email subscriptions, expressions in admin API responses, and
the approved-items-only Copilot setting.

## Existing tenants: change nothing first

The provider can't import tenant settings, so the first apply asserts every managed setting at once. On a
tenant that's been run by hand, do it in two stages.

1. **A first apply that changes nothing.** Put every setting whose posture isn't agreed yet in
   `excluded_settings`. For each on-scoped setting you do manage, give it the groups it has today through
   `security_groups`, including any automation identities on the two admin API settings. A deploy
   *replaces* a setting's group list, so a group you don't list is removed. Plan until the summary below
   shows no real changes, then apply. This gets everything into state.
2. **Waves.** Remove exclusions and swap existing groups for persona groups a few settings at a time. Each
   wave is a reviewable PR with a named owner, and the plan summary says exactly who gains and loses
   access.

## Reading the plan

The plan's change count overstates what will happen, because group and property ordering and similar
noise show up as updates. `scripts/summarise-plan.ps1` reports only the real differences:

```bash
terraform -chdir=tenant-settings plan -out=tfplan
terraform -chdir=tenant-settings show -json tfplan > plan.json
pwsh scripts/summarise-plan.ps1 -PlanJson plan.json
rm plan.json
```

For each setting that really changes it shows on/off, groups added and removed (by name where the tenant
has one), changed property values, and a flag on anything that takes access away: on for the whole
organisation today and groups only after, on today and off after, or a group removed. Put that summary in
the PR, not the raw plan count.

The summary and the plan both contain the tenant's own values and group IDs. Run them where the output
stays private, never in this public repo's workflows.

## Slow runs

- **Look at agent queueing first.** On Azure DevOps with a single parallel job, every stage and every other
  pipeline waits for the one agent, so most of a slow run is queue time, not Fabric API limits.
- **Storage firewall toggles take time to settle.** If the pipeline opens the state storage account's
  firewall for the run and closes it afterwards, the change takes a while to propagate, and an early
  success can be followed by a failure. Wait for several consecutive successful checks (for example, three
  successful blob listings a few seconds apart) before running `init`. A private endpoint or a self-hosted
  agent inside the network avoids the toggle altogether; see [remote-state.md](remote-state.md).
