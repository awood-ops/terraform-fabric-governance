# Personas

Access in this repo goes to **groups that stand for a kind of person**, never to named people. There are
two layers, and they answer different questions:

- **Tenant personas** (`tenant-settings/personas.tf`): *what may this person do anywhere in Fabric?*
  Create items, export data, use Copilot. These are the groups the on-scoped tenant settings are granted to.
- **Product personas** (`modules/fabric-vend`): *what may this person do in this data product?* Build in
  dev, review in test, read in prod. Every vended product gets its own set.

Someone typically needs one of each: an engineer on the sales product is in
`sg-fabric-finance-sales-engineers` (access to the product's workspaces) **and** `sg-fabric-tenant-fabric-builders`
(permission to create Fabric items at all). Neither layer implies the other.

All of them are plain Entra **security** groups with assigned membership. Fabric tenant settings don't
accept Microsoft 365 groups, and Power BI doesn't support dynamic groups. Nested groups aren't relied on
anywhere; add people (or an access package) directly.

## Tenant personas

Five persona groups cover the people, and three groups cover service principals. A group per on-scoped
setting was tried first and reached 18 or more groups, each needing an owner and a way to request access;
five is a number people can remember and explain.

Every on-scoped setting in `postures.json` belongs to a persona, and a `check` block fails the plan's
checks if the two ever disagree. A setting can still be pointed somewhere else per tenant with
`security_groups`, which wins over the persona.

| Persona (`sg-fabric-tenant-…`) | Who | Settings |
| --- | --- | --- |
| `fabric-builders` | Anyone who builds in Fabric | Create Fabric items; create workspaces; Git integration; Log Analytics connections for workspace admins; Power BI Desktop for Apps |
| `report-authors` | Report authors | SDK custom visuals; Power BI add-in for PowerPoint |
| `data-exporters` | People allowed to take data out | Export to Excel, CSV, Word, image, MHTML, XML; Excel live connection |
| `content-stewards` | Certifiers, master-data owners, org-wide app publishers | Certification; endorse master data; publish apps to the entire organisation |
| `ai-users` | Copilot users | Copilot and Azure OpenAI experiences |
| `sp-admin-read` | Service principals only | Read-only admin APIs (inventory, the drift check) |
| `sp-admin-write` | One service principal only | Admin APIs used for updates (applying tenant settings), and read-only admin APIs, which the apply also needs |
| `sp-automation` | Deployment and vending service principals | Create workspaces, connections and pipelines; call Fabric public APIs |

**If workspaces come from vending, take workspace creation off the builders.** Vending is what keeps naming,
capacity, groups and domain assignment consistent, and the vending identity creates workspaces through
`sp-automation`. Point `security_groups["CreateAppWorkspaces"]` at your platform team so only they can
create workspaces by hand.

**An on-scoped setting with no group stays off.** It never falls back to the whole organisation. That also
means a setting that's on for everyone today is switched off for everyone if its persona group is empty,
so fill the groups before the first apply.

Set `create_persona_groups = true` to create the groups, and `persona_group_ids` to use groups you already
have instead (for example the drift check's existing read-only group for `sp-admin-read`). Keep humans out
of the three `sp-` groups: the admin API settings grant read or write over the whole tenant.

**Keep the drift check's access.** Applying `AllowServicePrincipalsUseReadAdminAPIs` replaces its group
list with the `sp-admin-read` and `sp-admin-write` groups, so the drift check's service principal, and any
other automation that reads the admin APIs, has to be in one of them.

## Product personas

Each vended product gets workspaces per environment (by default a `data` workspace for lakehouses,
warehouses, pipelines and notebooks, and a `reports` workspace for semantic models and reports), and these
groups, named `sg-fabric-<domain>-<product>-<persona>`:

| Persona | dev | test | prod |
| --- | --- | --- | --- |
| `owners` | Admin (both) | Admin (both) | Admin (both) |
| `engineers` | Contributor on data, Viewer on reports | Viewer on data | none |
| `analysts` | Contributor on reports, Viewer on data | Viewer on reports | none |
| `testers` | none | Viewer on reports | none |
| `consumers` | none | none | Viewer on reports |
| deployer (service principal) | none | Contributor (both) | Contributor (both) |

The principles behind the matrix, all from Microsoft's Fabric guidance:

- **Nobody authors in prod.** Content reaches test and prod through the deployer, by deployment pipeline
  or CI, never by hand. Each product gets a deployment pipeline per workspace kind with a stage per
  environment; its owners and the deployer are pipeline admins.
- **No development identities in production by default.** Engineers and analysts have no prod role. If
  they need to diagnose a prod issue, that's an elevation, not a standing grant.
- **Consumers read, nothing more.** Viewer on consumption content only. Admin, Member and Contributor all
  carry broad data access that OneLake security roles can't narrow, so they're never a workaround for a
  missing data permission. For a curated experience, publish an app and grant its audience instead.
- **Admin is small.** Only the accountable owners. Prefer PIM-eligible membership for the owners group
  where you can.
- **Owners run their own membership.** Owners are made owners of every group the vend creates, and
  Terraform ignores membership of every group except `owners`, so access requests go to the product's
  owners (or an Entra access package with approval and expiry) rather than to the platform team.

A product can replace the matrix with its own `persona_roles`, keyed `"<workspace kind>.<env>"`. The example
in `vending/terraform.tfvars.example` vends a single-workspace product with only owners, engineers and
consumers. Personas with no assignments don't get a group.

### PIM for Groups

Standing Admin is the thing to avoid, so a product can put persona groups under **Privileged Identity
Management** (`pim` on the product, or `pim_default` for everyone). Membership becomes *eligible*: people
activate it for up to `max_activation` (default 8 hours), with MFA and a justification, and with approval if
`approver_object_ids` is set. Eligibility itself expires (default a year) and has to be renewed.

- **Default: the `owners` group only**, since that's where workspace Admin lives. Add other personas (for
  example `engineers`, if dev access should be just-in-time too) with `personas` and their people with
  `eligible_members`.
- **PIM groups aren't owned by the product's owners.** A group owner can add members directly, which would
  let an owner make themselves permanently active and skip activation. Their eligible members are managed in
  Terraform instead; every other group stays owned by the product owners.
- Needs **Microsoft Entra ID P2 or ID Governance** licences for the eligible users. There's no separate
  onboarding step: a group is onboarded into PIM when its policy is first set.

Prod workspaces get a **workspace identity**, so items connect to sources as the workspace rather than as a
person or a shared secret. Change it per product with `identity_for_envs`.

### Git

Set `git` on a product, or `git_default` for one repository shared by every product, and each workspace kind
is connected to its own folder (`/<product>/data`, `/<product>/reports`). **By default only dev is
connected**: people commit from dev, and test and prod are fed by the deployment pipeline, which is what
keeps prod free of hand edits. Connect more environments through `branches` (for example
`{ dev = "develop", test = "release" }`) when CI deploys each environment from its own branch instead.

A service principal can only connect a workspace through a **Fabric connection** holding the Git credential
(a GitHub token or an Azure DevOps service principal connection), so `connection_id` is required, and the
vending identity needs Owner or User on that connection. New workspaces initialise with `PreferRemote`, so
whatever is already in the branch folder wins.

Repository permissions (who can push, who must review) live in GitHub or Azure DevOps, not here. Mirror the
personas: engineers and analysts can push branches, owners approve PRs into the branch dev syncs from.

## Domains, or not

**Domains are optional.** Leave `domains` empty and omit `domain` on products, and nothing about access
changes: names just start with the product (`sales-data-dev`, `sg-fabric-sales-engineers`) and no domain
assignment is made. That suits a central team running one platform, where a data mesh would be ceremony.
You can add domains later; products without one keep their names.

Not using domains also means the vending identity never needs the admin write APIs. See
[permissions.md](permissions.md#vending-vending).

When you do use them:

Domains organise and delegate; they **don't grant or restrict access**. Everyone can see every domain, and
a workspace's domain changes nothing about who can open it.

- **Domain admins** (`sg-fabric-domain-<domain>-admins`) should be the business owners or designated experts
  for that area. They manage the domain's description, contributors and any tenant settings delegated to
  domains. Subdomains take no admins of their own.
- **Workspace assignment is done by Terraform**, so nobody else needs to assign workspaces to domains.
  The provider can't set who is allowed to, and the portal default is **everyone in the organisation**.
  After creating a domain, set **Domain settings > Contributors** to *Only tenant admins and domain admins*.
- `fabric_domain_workspace_assignments` is a provider **preview** resource, so the vending root enables
  `preview = true`.
