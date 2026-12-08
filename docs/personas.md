# Personas

Access in this repo goes to **groups that stand for a kind of person**, never to named people. There are
two layers, and they answer different questions:

- **Tenant personas** (`tenant-settings/personas.tf`): *what may this person do anywhere in Fabric?*
  Create items, export data, use Copilot. These are the groups the on-scoped tenant settings are granted to.
- **Product personas** (`modules/fabric-vend`): *what may this person do in this data product?* Build in
  dev, review in test, read in prod. Every vended product gets its own set.

Someone typically needs one of each: an engineer on the sales product is in
`sg-fabric-finance-sales-engineers` (access to the product's workspaces) **and** `sg-fabric-tenant-creators`
(permission to create Fabric items at all). Neither layer implies the other.

All of them are plain Entra **security** groups with assigned membership. Fabric tenant settings don't
accept Microsoft 365 groups, and Power BI doesn't support dynamic groups. Nested groups aren't relied on
anywhere; add people (or an access package) directly.

## Tenant personas

Every on-scoped setting in `postures.json` belongs to exactly one persona, and a `check` block fails the
plan's checks if the two ever disagree. A setting can still be pointed somewhere else per tenant with
`security_groups`, which wins over the persona.

| Persona (`sg-fabric-tenant-…`) | Who | Settings |
| --- | --- | --- |
| `platform-admins` | The platform team | Create workspaces; Log Analytics connections for workspace admins |
| `creators` | Anyone who builds in Fabric | Create Fabric items; Git integration; SDK visuals; Power BI Desktop for Apps |
| `data-exporters` | People allowed to take data out | Export to Excel, CSV, Word, image, MHTML, XML; Excel live connection; PowerPoint add-in |
| `data-stewards` | Certifiers and master-data owners | Certification; endorse master data |
| `app-publishers` | Publishers of org-wide apps | Publish apps to the entire organisation |
| `ai-users` | Copilot users | Copilot and Azure OpenAI experiences |
| `sp-admin-read` | Service principals only | Read-only admin APIs (inventory, the drift check) |
| `sp-admin-write` | One service principal only | Admin APIs used for updates (applying tenant settings) |
| `sp-automation` | Deployment and vending service principals | Create workspaces, connections and pipelines; call Fabric public APIs |

**Workspace creation is for the platform team only.** Everyone else gets workspaces through vending, which
is what keeps naming, capacity, groups and domain assignment consistent. The vending identity creates them
through `sp-automation`.

Set `create_persona_groups = true` to create the groups, and `persona_group_ids` to use groups you already
have instead (for example the drift check's existing read-only group for `sp-admin-read`). Keep humans out
of the three `sp-` groups: the admin API settings grant read or write over the whole tenant.

**Keep the drift check's access.** Applying `AllowServicePrincipalsUseReadAdminAPIs` replaces its group
list with the `sp-admin-read` group, so the drift check's service principal has to be in it.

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

Prod workspaces get a **workspace identity**, so items connect to sources as the workspace rather than as a
person or a shared secret. Change it per product with `identity_for_envs`.

## Domains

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
