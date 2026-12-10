# Fabric governance with Terraform

**Microsoft Fabric tenant settings as code, with a weekly check for settings Microsoft adds or retires.**

This is the Terraform counterpart to [bicep-fabric-extension](https://github.com/awood-ops/bicep-fabric-extension).
Bicep needed a custom local extension to reach the Fabric API; Terraform doesn't, because Microsoft's
[`microsoft/fabric`](https://registry.terraform.io/providers/microsoft/fabric/latest) provider already has a
`fabric_tenant_setting` resource. So this repo is mostly a posture baseline and the plumbing around it:

- **`tenant-settings/`** manages every tenant setting with a security answer, from one file,
  [`postures.json`](tenant-settings/postures.json): 187 settings, of which it manages 179, leaves 3 for
  you to decide, 3 waiting on a parent setting the baseline leaves off, and 2 (Private Link and the public
  access block) deliberately alone.
- **`drift/`** compares the tenant's live list of settings with `postures.json` and is what the weekly
  workflow runs. It declares no resources, needs no state, and outputs Microsoft's metadata only.
- **`vending/`** vends data products: domains, then per product a set of persona groups, workspaces for
  each environment on that environment's capacity, role assignments from a persona matrix, deployment
  pipelines and domain assignment. Think subscription vending, for Fabric.

Access throughout goes to **persona groups**, never named people: tenant personas for what someone may do
anywhere in Fabric, product personas for what they may do in one product. See
[`docs/personas.md`](docs/personas.md).

The reasoning behind every posture lives in the Bicep repo's
[tenant settings guidance](https://github.com/awood-ops/bicep-fabric-extension/blob/main/docs/tenant-settings-guidance.md);
`postures.json` here is a port of its `scripts/baseline.json`.

## Postures

| Posture | What Terraform does |
| --- | --- |
| `off` | Manages the setting, `enabled = false` |
| `on` | Manages the setting, `enabled = true` |
| `on-scoped` | Manages the setting, `enabled = true`, scoped to its persona's groups. **With no group yet it stays off**, never on for the whole tenant (the two admin API settings fail the plan instead) |
| `decide` | Listed but not managed. The answer depends on something only you know |
| `excluded` | Listed but not managed. Private Link and the public access block, which need their own sequenced change |

Some settings name a `parent`: Fabric rejects updates to them while the parent is off. They apply after
everything else, and only while their parent is managed and on. See
[`docs/deploying.md`](docs/deploying.md#settings-that-depend-on-others).

On-scoped settings are granted to the [tenant persona](docs/personas.md#tenant-personas) they belong to:
five persona groups (`fabric-builders`, `report-authors`, `data-exporters`, `content-stewards`, `ai-users`)
plus three for service principals, instead of a group per setting.
`create_persona_groups = true` creates them; `persona_group_ids` uses ones you already have.

A few settings carry property values (retention periods, the outage notification group, help links).
Placeholder values in `<angle brackets>` also fail the plan until you set them through `property_values`.

Removing a setting from management leaves it as it is (`delete_behaviour = "NoChange"`) rather than
switching it off.

## Running it

```bash
az login
export FABRIC_USE_CLI=true

cd tenant-settings
cp terraform.tfvars.example terraform.tfvars   # gitignored; fill in real group IDs and URLs
terraform init
terraform plan
```

**Read the first plan carefully.** The provider can't import tenant settings (they always exist, so
"create" just updates the setting), which means the first apply asserts all 179 managed settings at once.
Anything in your tenant that differs from `postures.json` changes on apply. Use `excluded_settings` to hold
back any you aren't ready for, and `scripts/summarise-plan.ps1` to see which changes are real: the plan's
own count includes ordering noise. On a tenant already in use, make the first apply change nothing and
then move in waves; [`docs/deploying.md`](docs/deploying.md) has the sequence and the prerequisites.

The identity that applies needs **Service principals can access admin APIs used for updates** and
**Service principals can access read-only admin APIs** (or a human Fabric administrator running it
locally). Changes to either take up to about 15 minutes to reach the API.

**Keep the drift check's access.** A deploy *replaces* each setting's group list. If the weekly drift
check, or any other automation, reads the admin APIs in this tenant, its group must be the `sp-admin-read`
persona or listed alongside it, or the apply removes its access.

### State

State holds every managed setting's value and the groups it's scoped to, so it belongs somewhere private.
Remote state isn't set up in this repo yet. [`docs/remote-state.md`](docs/remote-state.md) covers an Azure
Storage backend with OIDC and no shared keys; `tenant-settings/backend.tf` has the block ready to
uncomment. Until then, run locally and treat the local state file as sensitive.

## The weekly drift check

`.github/workflows/check-tenant-settings.yml` runs on Mondays at 08:00 UTC and on demand:

1. Plans the `drift/` root, which reads `fabric_tenant_settings` and compares the setting names with
   `postures.json`.
2. If Microsoft added settings, adds them to `postures.json` as `decide`, so nothing new is managed until
   someone classifies it. If settings were retired, removes them.
3. Opens a PR with a table of the changes: name, title, group and whether it can be scoped. Never the
   tenant's own values, since the repo and its logs are public.

The plan file does hold the data source's full read, including the tenant's values, so it never leaves the
runner: it isn't printed, uploaded or cached, and it's deleted after the outputs are read.

**What it doesn't do** is compare the tenant's values with `postures.json`. That's `terraform plan` in
`tenant-settings/`, which needs state and prints values, so run it where the output stays private:
locally, or in a private repo or pipeline once remote state exists. `tenant-settings/` also carries the same
catalogue comparison as a `check` block, so a local plan warns about new or retired settings too.

It runs as two jobs so that no single job holds both credentials: `check` signs in to the tenant with a
read-only GitHub token, and `propose` pushes the drift branch and opens the PR but never talks to the tenant
and runs only GitHub's own actions and the `gh` CLI.

### One-time setup

The same as the Bicep repo, and the same read-only identity can serve both: it just needs a federated
credential per repository.

1. **A read-only identity.** An app registration with no API permissions and no secret, in a security group
   that is the only one allow-listed on **Service principals can access read-only admin APIs**. The admin
   APIs reject a service principal that has admin-consent permissions for Power BI or Fabric. Full commands
   are in the Bicep repo's README under *One-time setup*.

2. **A GitHub environment only `main` can use**, so a workflow on any other branch can't get a tenant token:

   ```bash
   gh api -X PUT repos/{owner}/{repo}/environments/fabric-drift --input - <<'EOF'
   {"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
   EOF
   gh api -X POST repos/{owner}/{repo}/environments/fabric-drift/deployment-branch-policies -f name=main -f type=branch
   ```

3. **The federated credential.** GitHub's OIDC subject includes the owner's and repository's numeric IDs,
   and Entra matches it exactly; a plain `repo:<owner>/<repo>:...` subject fails with `AADSTS700213`.

   ```bash
   ownerId=$(gh api repos/{owner}/{repo} --jq .owner.id)
   repoId=$(gh api repos/{owner}/{repo} --jq .id)

   az ad app federated-credential create --id "$appId" --parameters "{
     \"name\": \"github-<repo>-fabric-drift\",
     \"issuer\": \"https://token.actions.githubusercontent.com\",
     \"subject\": \"repo:<owner>@$ownerId/<repo>@$repoId:environment:fabric-drift\",
     \"audiences\": [\"api://AzureADTokenExchange\"]
   }"
   ```

4. **Variables, a label, and permission to open the PR.** Neither ID is a secret with OIDC.

   ```bash
   gh variable set FABRIC_READER_CLIENT_ID --body "$appId"
   gh variable set FABRIC_TENANT_ID --body "<tenantId>"
   gh label create tenant-settings
   gh api -X PUT repos/{owner}/{repo}/actions/permissions/workflow -f default_workflow_permissions=read -F can_approve_pull_request_reviews=true
   ```

Then run it once with `gh workflow run check-tenant-settings.yml`.

## Vending data products

```bash
cd vending
cp terraform.tfvars.example terraform.tfvars   # gitignored: capacities, domains, products, owners
terraform init
terraform plan
```

Each entry in `products` becomes, by default:

- **Groups** `sg-fabric-<domain>-<product>-{owners,engineers,analysts,testers,consumers}`, owned by the
  product's owners so they manage membership themselves.
- **Workspaces** `<domain>-<product>-{data,reports}-{dev,test,prod}`, each on that environment's capacity,
  with a workspace identity in prod.
- **Roles** from the persona matrix: owners Admin everywhere, engineers and analysts build in dev and read
  in test, testers read test, consumers read prod, and nobody but the deployer writes to test or prod.
- **Deployment pipelines**, one per workspace kind, dev to test to prod.
- **Domain assignment** to the product's domain or subdomain, if it has one. Domains are optional: a
  central platform without a data mesh just leaves them out.
- **Optionally, Git**: dev connected to a branch folder per workspace kind, test and prod fed by the
  pipeline.
- **Optionally, PIM**: the owners group (or any persona) becomes eligible-only, activated just in time with
  MFA and a justification.

[`docs/personas.md`](docs/personas.md) has the full matrix and the reasoning, and how to give a product its
own. [`docs/permissions.md`](docs/permissions.md) lists exactly what each identity needs (Fabric tenant
personas, capacity contributor, Graph permissions, PIM licensing). It needs remote state like any real
deployment.

## Tests

`.github/workflows/validate.yml` runs on every PR and push to `main`, with no credentials and no tenant:

- `terraform fmt` and `validate` for every root.
- **`terraform test`** in `tenant-settings/tests/`, planning against mocked providers: children apply after
  their parents and drop out when the parent isn't on, an on-scoped setting with no group stays off, the
  admin API settings and unset placeholders fail the plan, the read-only admin API setting includes the
  write persona, and `excluded_settings` leaves a setting alone.
- **Pester** in `tests/`: `scripts/summarise-plan.ps1` against a hand-made plan (`tests/fixtures/plan.json`)
  covering ordering noise, live values, unknown groups and every flag.
- A `postures.json` check: known postures, and every `parent` exists and isn't nested.

### Security tests

`tests/Security.Tests.ps1` runs with the rest, and `.github/workflows/security.yml` runs zizmor on PRs and
weekly:

- **Posture guardrails.** About 30 security-critical settings are pinned in the test as well as in
  `postures.json` (the same list as bicep-fabric-extension's). Loosening one, or making an admin API setting
  tenant-wide, fails until the test changes too. A `terraform test` run also proves that with every persona
  filled, the admin API settings reach only the service principal groups.
- **No tenant data in the repo.** Every tracked file is checked for real-looking GUIDs, email addresses
  outside example domains, JWTs, private keys and client secrets.
- **The drift check can't leak.** The drift root declares no resources, and no output references a value,
  group, property or delegation attribute. `update-postures.ps1` is run against a plan whose prior state
  holds tenant values: none may reach the PR summary or `postures.json`, new settings must land as
  `decide`, and a truncated list must exit 2 rather than propose removals.
- **Plans never leave the runner.** No workflow plans or applies `tenant-settings/`, plan files are written
  only under the runner's temp directory, `terraform show -json` is never printed, and nothing uploads or
  caches a plan.
- **Workflow trust boundaries.** Default-deny permissions, full-SHA pins, no persisted checkout token, no
  `pull_request_target`, and Entra tokens only in the main-only `fabric-drift` environment, never alongside
  repository write access.

Locally: `terraform -chdir=tenant-settings test` and `Invoke-Pester tests` (needs `powershell-yaml`).

## Licence

MIT. See [LICENSE](LICENSE).
