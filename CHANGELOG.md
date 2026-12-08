# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- `tenant-settings/`: every Fabric tenant setting with a security answer managed through the
  `microsoft/fabric` provider's `fabric_tenant_setting`, driven by `postures.json` (ported from
  bicep-fabric-extension's `scripts/baseline.json`): 187 settings, 179 managed, 3 `decide`, 5 excluded.
  On-scoped settings and placeholder property values fail the plan until filled in, and a `check` block
  warns when Microsoft adds or retires settings.
- `drift/` and a weekly GitHub Actions workflow that compares the live setting list with `postures.json`
  and opens a PR adding new settings as `decide` or removing retired ones. No resources, no state,
  Microsoft metadata only; OIDC through a main-only `fabric-drift` environment; read-only and write jobs
  split.
- `examples/workspace-domain/`: groups per role, a workspace on a capacity, and a domain that owns it.
- `docs/remote-state.md`: Azure Storage backend with Entra-only access, documented but not set up yet.
