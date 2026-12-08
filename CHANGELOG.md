# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Tenant personas (`tenant-settings/personas.tf`): nine security groups (`platform-admins`, `creators`,
  `data-exporters`, `data-stewards`, `app-publishers`, `ai-users`, `sp-admin-read`, `sp-admin-write`,
  `sp-automation`) that the 22 on-scoped settings are granted to, created with `create_persona_groups` or
  supplied through `persona_group_ids`. A `check` block keeps the mapping and `postures.json` in step.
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
  bicep-fabric-extension's `scripts/baseline.json`): 187 settings, 179 managed, 3 `decide`, 5 excluded.
  On-scoped settings and placeholder property values fail the plan until filled in, and a `check` block
  warns when Microsoft adds or retires settings.
- `drift/` and a weekly GitHub Actions workflow that compares the live setting list with `postures.json`
  and opens a PR adding new settings as `decide` or removing retired ones. No resources, no state,
  Microsoft metadata only; OIDC through a main-only `fabric-drift` environment; read-only and write jobs
  split.
- `docs/remote-state.md`: Azure Storage backend with Entra-only access, documented but not set up yet.
