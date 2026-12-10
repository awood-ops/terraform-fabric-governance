# Permissions

What each identity needs to run this repo, kept to the minimum. Use a **separate identity per job**: the
one that watches should never be the one that changes, and the one that vends workspaces doesn't need to
rewrite tenant settings.

All of them can be either kind of workload identity:

- **An app registration with a federated credential** (GitHub Actions or Azure DevOps OIDC). No secret
  exists to leak. Scope each credential to one repository and one environment or service connection.
- **A user-assigned managed identity**, when Terraform runs on Azure compute (a self-hosted runner or agent,
  or an Azure DevOps service connection backed by one). Microsoft Graph app roles can't be granted to a
  managed identity in the portal; use `az rest` or Microsoft Graph PowerShell.

Either way, Fabric sees a service principal. Two rules apply to every one of them:

- It must have **no admin-consent API permissions for Power BI or Fabric** on the app registration. Fabric
  access comes only from the tenant settings and roles below, and the admin APIs reject a principal that has
  them.
- The tenant personas below are groups. Put the service principal in the persona group; don't grant the
  setting to the principal directly.

## At a glance

| Identity | Fabric tenant persona | Fabric roles | Microsoft Graph application permissions | Other |
| --- | --- | --- | --- | --- |
| Drift check | `sp-admin-read` | none | none | none |
| Tenant settings | `sp-admin-write` | none | `Group.Create`, `Application.Read.All`, `User.Read.All` *(only with `create_persona_groups`)* | State: Storage Blob Data Contributor |
| Vending | `sp-automation`, plus `sp-admin-write` *if you use domains* | Capacity **contributor** on every capacity; Owner or User on each Git connection | `Group.Create`, `User.Read.All`, `Application.Read.All`; plus `PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup` and `RoleManagementPolicy.ReadWrite.AzureADGroup` *if you use PIM* | State: Storage Blob Data Contributor |
| Deployer | `sp-automation` | Granted by the vend: workspace Contributor on test and prod, deployment pipeline Admin | none | none |

## Drift check

Reads the list of tenant settings and nothing else.

- **Fabric:** member of the `sp-admin-read` group, which is the only group on *Service principals can
  access read-only admin APIs*. That grants read access to everything the admin APIs expose, so it's
  still worth guarding: no humans in the group.
- **Graph, Azure:** nothing.
- **GitHub:** federated credential on the main-only `fabric-drift` environment (see the README).

## Tenant settings (`tenant-settings/`)

Applies the posture to every managed setting.

- **Fabric:** member of `sp-admin-write`, the only group on *Service principals can access admin APIs used
  for updates*. The persona is also granted *read-only admin APIs*, because the provider lists settings
  before updating one; without it the apply fails with `InsufficientScopes`. This is the most privileged identity here, since it can change any tenant setting, so it
  should be the only member and should run where its plans stay private (see
  [remote-state.md](remote-state.md#where-plan-and-apply-should-run)).
- **Graph**, only when `create_persona_groups = true`:
  - `Group.Create` to create the eight persona groups. The identity makes itself owner of each, which is
    what lets it keep managing them without the much broader `Group.ReadWrite.All`.
  - `Application.Read.All`, because the owner it adds is a service principal (itself).
  - `User.Read.All` if you add people to the groups through Terraform.
- **State:** Storage Blob Data Contributor on the state container.

**Bootstrap order.** This identity grants itself nothing: a Fabric administrator first enables *admin APIs
used for updates* for a group containing it, by hand or with the first apply run as a human. After that it
maintains its own setting like any other, so keep it in `sp-admin-write`, or the apply locks itself out.

## Vending (`vending/`)

Creates groups, workspaces, role assignments, deployment pipelines, Git connections, PIM settings, and
optionally domains.

- **Fabric:**
  - Member of `sp-automation`, which holds *Service principals can use Fabric APIs* and *Service principals
    can create workspaces, connections, and deployment pipelines*.
  - **Capacity contributor** on every capacity in `capacities` (capacity settings > *Contributor
    permissions* > specific users or security groups; granting it to the `sp-automation` group covers
    every automation identity at once). Assigning a workspace to a capacity needs this as well as workspace
    admin, which the vend has because it created the workspace.
  - **Domains only:** domains, their role assignments and workspace assignments use admin APIs, so a vending
    identity that manages domains also needs `sp-admin-write`. That's tenant-wide admin write for a job
    that otherwise needs very little. Alternatives: run without domains, or create domains once as a
    human Fabric administrator and leave `domains` empty in the automated run.
  - **Git:** Owner or User on each Fabric connection named in `git` or `git_default`. A service principal can
    only connect a workspace to Git through a connection, never with its own sign-in.
- **Graph:**
  - `Group.Create` for the persona and domain admin groups. As with tenant settings, the identity owns
    every group it creates, so it needs no broader group permission to change them later, including adding
    owners as members.
  - `User.Read.All` to add people as owners and members; `Application.Read.All` because the identity adds
    itself (a service principal) as an owner.
  - **PIM only:** `RoleManagementPolicy.ReadWrite.AzureADGroup` for the activation policy and
    `PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup` for eligible membership. PIM for Groups also
    needs **Microsoft Entra ID P2 or ID Governance licences** for the people made eligible.
- **Workspace identities** need nothing extra: Fabric creates and owns their app registrations, and the
  vend only needs to be workspace admin.
- **State:** Storage Blob Data Contributor on the state container.

## Deployer

Promotes content from dev to test to prod (deployment pipelines, or a tool such as `fabric-cicd` from CI).

- **Fabric:** member of `sp-automation` to call the public APIs. Its workspace and pipeline roles come
  from the vend: Contributor on every test and prod workspace and Admin on each deployment pipeline. It has
  no role in dev, which only people write to.
- **Graph, Azure:** nothing.

`sp-automation` also lets members create workspaces. If that's broader than you want for the deployer,
split it: a deployer-only group holding just *Service principals can use Fabric APIs* through
`security_groups["ServicePrincipalAccessPermissionAPIs"]`.

## Running it as a person instead

For a first run, or while the identities above don't exist yet:

| To run | Roles |
| --- | --- |
| `tenant-settings/` | Fabric Administrator; Groups Administrator if creating persona groups |
| `vending/` | Capacity contributor on each capacity; Fabric Administrator if using domains; Groups Administrator; Privileged Role Administrator if using PIM |

Use PIM for these roles too, and activate them only for the run.
