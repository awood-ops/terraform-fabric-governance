# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Tenant personas (`tenant-settings/personas.tf`): five persona groups (`fabric-builders`, `report-authors`,
  `data-exporters`, `content-stewards`, `ai-users`) and three service principal groups (`sp-admin-read`,
  `sp-admin-write`, `sp-automation`) that the 22 on-scoped settings are granted to, created with
  `create_persona_groups` or supplied through `persona_group_ids`. A `check` block keeps the mapping and
  `postures.json` in step. `sp-admin-write` is also granted the read-only admin API setting, which the
  apply needs (`InsufficientScopes` otherwise).
- Setting dependencies: a `parent` in `postures.json` for settings Fabric won't update while another is off
  (`DependentTenantSettingUpdateBlocked`). Children apply in `fabric_tenant_setting.dependent` after the
  rest, and only while their parent is managed and on; `moved` blocks carry over the five already managed.
  Six links confirmed in a live deploy, two inferred.
- `scripts/summarise-plan.ps1`: the real changes in a tenant-settings plan, groups added and removed, and a
  flag on anything that takes access away, since the plan's own count includes ordering noise.
- `docs/deploying.md`: prerequisites, dependencies, a no-op first apply then waves for existing tenants,
  reading the plan, admin API propagation, and slow runs (agent queueing, storage firewall toggles).
- `terraform test` with mocked providers for the dependency, scoping, placeholder and exclusion logic, and
  Pester tests for `scripts/summarise-plan.ps1` against a fixture plan, both run in the validate workflow,
  which also checks every `parent` exists and isn't nested.
- Security tests and `.github/workflows/security.yml`: posture guardrails, admin API settings reachable only
  by service principal groups, no tenant data in tracked files, drift outputs and `update-postures.ps1`
  proven not to leak tenant values, plan files kept on the runner, workflow trust-boundary checks, and
  zizmor on PRs and weekly.
- `modules/fabric-vend` and the `vending/` root: domains and subdomains with admin groups, then per data
  product a set of persona groups owned by the product's owners, workspaces per environment and kind on
  per-environment capacities, a role matrix (nobody but the deployer writes to test or prod; consumers
  read prod only), deployment pipelines, workspace identity in prod, and domain assignment. Replaces
  `examples/workspace-domain`, which used a preview resource without enabling preview mode.
- Vending options: **domains are optional** (products without one are named from the product and get no
  domain assignment); **Git** connects dev (or any environments, via `branches`) to a folder per workspace
  kind through a Fabric connection, per product or from `git_default`; **PIM for Groups** makes the owners
  group (or any persona) eligible-only with an activation policy, per product or from `pim_default`.
- Every group is owned by the identity that creates it, so it needs `Group.Create` rather than
  `Group.ReadWrite.All`.
- `docs/personas.md`: both persona layers, the matrix and the reasoning behind it, PIM, Git, and running
  without domains.
- `docs/permissions.md`: what each identity (drift check, tenant settings, vending, deployer) needs across
  Fabric, capacities, Microsoft Graph and state, as a workload identity or a person.

- `tenant-settings/`: every Fabric tenant setting with a security answer managed through the
  `microsoft/fabric` provider's `fabric_tenant_setting`, driven by `postures.json` (ported from
  bicep-fabric-extension's `scripts/baseline.json`): 187 settings, 179 managed, 3 `decide`, 3 waiting on
  a parent the baseline leaves off, 2 excluded (Private Link and the public access block; the three
  workspace-level networking settings are managed on, since they only let workspace admins add
  restrictions). An on-scoped setting with no group stays off rather than going tenant-wide (the two admin
  API settings fail the plan instead), placeholder property values fail the plan, and `check` blocks warn
  about unscoped settings and when Microsoft adds or retires settings.
- `drift/` and a weekly GitHub Actions workflow that compares the live setting list with `postures.json`
  and opens a PR adding new settings as `decide` or removing retired ones. No resources, no state,
  Microsoft metadata only; OIDC through a main-only `fabric-drift` environment; read-only and write jobs
  split.
- `docs/remote-state.md`: Azure Storage backend with Entra-only access, documented but not set up yet.
