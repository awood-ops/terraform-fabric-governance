# Remote state

**Status: documented, not yet set up.** Until it is, run `tenant-settings/` locally and treat the local
`terraform.tfstate` as sensitive. It's gitignored.

## Why it matters more than usual here

The provider can't import tenant settings, so state is the only record of what Terraform manages. Lose it
and the next plan shows all 179 managed settings as "to create", which is harmless (create just updates the
setting) but hides real drift in noise until the next apply.

State also holds the tenant's actual configuration: every managed setting's value, the security group IDs
each is scoped to, and any property values such as help links or the outage notification group. That is
exactly what the public side of this repo is designed never to show, so state goes somewhere private and
access-controlled, never into the repo or a CI artifact.

## Azure Storage backend

The usual choice, and it needs no secrets: Terraform reaches the blob with Entra ID (OIDC in CI, your
`az login` locally), and shared keys are switched off so there's no key to leak.

```bash
rg=rg-fabric-tfstate
sa=stfabrictfstate$RANDOM        # 3-24 lowercase letters and digits, globally unique
loc=uksouth

az group create -n $rg -l $loc
az storage account create -n $sa -g $rg -l $loc \
  --sku Standard_ZRS --kind StorageV2 \
  --min-tls-version TLS1_2 \
  --allow-blob-public-access false \
  --allow-shared-key-access false
az storage account blob-service-properties update -n $sa -g $rg \
  --enable-versioning true \
  --enable-delete-retention true --delete-retention-days 30 \
  --enable-container-delete-retention true --container-delete-retention-days 30
az storage container create -n tfstate --account-name $sa --auth-mode login
```

Versioning plus soft delete means a bad apply or a deleted blob can be rolled back. Terraform locks state
with a blob lease, so two runs can't write at once.

**Access.** Grant **Storage Blob Data Contributor** on the `tfstate` container (not the account or
subscription) to whoever runs plan and apply: your own account for local runs, and the apply identity if
CI ever applies. With shared keys off, nothing else can read it, including people with only `Contributor`
on the resource group.

```bash
scope=$(az storage account show -n $sa -g $rg --query id -o tsv)/blobServices/default/containers/tfstate
az role assignment create --assignee <object id> --role "Storage Blob Data Contributor" --scope "$scope"
```

**Network.** GitHub-hosted runners have no fixed IP, so a storage firewall would lock them out. With
shared keys off and Entra-only access the public endpoint is acceptable for most; if policy requires a
private endpoint, CI needs a self-hosted runner or agent inside that network.

Then uncomment the block in `tenant-settings/backend.tf`, fill in the names, and run
`terraform init -migrate-state` to move any local state across.

For CI, the backend reads the same OIDC token as the provider, configured through its own variables:
`ARM_USE_OIDC=true`, `ARM_CLIENT_ID`, `ARM_TENANT_ID` and `ARM_SUBSCRIPTION_ID`.

## Where plan and apply should run

Plan and apply against `tenant-settings/` print the tenant's values. **Actions logs on a public repo are
public**, so don't run them in this repo's workflows. Options, most private first:

- **Locally**, as a Fabric administrator, against the remote backend.
- **A private repo or Azure DevOps project** that consumes this one (as a module source or a fork) and
  holds the real `terraform.tfvars`. Give the apply identity its own app registration with **Service
  principals can access admin APIs used for updates**, scoped to a group containing only it, and put the
  apply job behind an environment with a required reviewer.

The read-only drift identity is never the apply identity. Detection shouldn't depend on the identity it's
watching, and the weekly check needs no write access at all.
