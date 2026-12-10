variable "domain" {
  description = "Short domain name, used as a prefix in workspace and group names (e.g. \"finance\"). Null for no domain: names start with the product."
  type        = string
  default     = null

  validation {
    condition     = var.domain == null || can(regex("^[a-z][a-z0-9-]{1,19}$", var.domain))
    error_message = "domain must be 2-20 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "product" {
  description = "Short data product name, used in workspace and group names (e.g. \"sales\")."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,29}$", var.product))
    error_message = "product must be 2-30 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "description" {
  description = "What the product is for. Goes on every workspace and group."
  type        = string
}

variable "owner_object_ids" {
  description = "Object IDs of the accountable owners. They join the owners group and own every group the vend creates, so they manage membership themselves."
  type        = list(string)

  validation {
    condition     = length(var.owner_object_ids) > 0
    error_message = "A product needs at least one accountable owner."
  }
}

variable "capacities" {
  description = "Environment => Fabric capacity ID. A separate capacity per environment is the recommended isolation. Order comes from environment_order."
  type        = map(string)
}

variable "environment_order" {
  description = "Promotion order, used for deployment pipeline stages. Environments not in capacities are skipped."
  type        = list(string)
  default     = ["dev", "test", "prod"]
}

variable "workspaces" {
  description = "Workspace kinds to create per environment. The default splits engineering (data) from consumption (reports), so report authors needn't have authoring access to source data."
  type        = map(string)
  default = {
    data    = "Lakehouses, warehouses, pipelines and notebooks."
    reports = "Semantic models and reports for consumers."
  }
}

variable "persona_roles" {
  description = "Persona => { \"<workspace kind>.<environment>\" = workspace role }. Null uses the default matrix (see locals.tf). Personas with no assignments get no group."
  type        = map(map(string))
  default     = null
}

variable "deployer" {
  description = "Service principal that deploys content between stages (e.g. fabric-cicd or a deployment pipeline run from CI). Gets deployer_role on every non-dev workspace and Admin on the deployment pipelines."
  type = object({
    object_id = string
  })
  default = null
}

variable "deployer_role" {
  description = "Workspace role for the deployer on test and later stages."
  type        = string
  default     = "Contributor"
}

variable "workspace_identity_environments" {
  description = "Environments whose workspaces get a workspace identity, so items authenticate to sources as the workspace rather than as a person or shared secret."
  type        = list(string)
  default     = ["prod"]
}

variable "create_deployment_pipelines" {
  description = "Create a Fabric deployment pipeline per workspace kind, with a stage per environment."
  type        = bool
  default     = true
}

variable "git" {
  description = <<-EOT
    Connect workspaces to Git. Null for no Git. By default only dev is connected (branches = { dev = "main" }):
    people commit from dev, and test and prod are fed by the deployment pipeline, so nobody authors there.
    Add an environment to branches to connect it too, e.g. when CI deploys each environment from its own branch.
    A service principal can only connect through a Fabric connection that holds the Git credential, so
    connection_id is required. Each workspace kind gets its own folder: <directory>/<kind>.
  EOT
  type = object({
    provider_type = string
    connection_id = string
    repository    = string
    owner         = optional(string)
    organization  = optional(string)
    project       = optional(string)
    directory     = optional(string, "")
    branches      = optional(map(string), { dev = "main" })
  })
  default = null

  validation {
    condition     = var.git == null || contains(["GitHub", "AzureDevOps"], try(var.git.provider_type, ""))
    error_message = "git.provider_type must be GitHub or AzureDevOps."
  }
  validation {
    condition = var.git == null || (
      try(var.git.provider_type, "") == "GitHub" ? try(var.git.owner, null) != null :
      try(var.git.organization, null) != null && try(var.git.project, null) != null
    )
    error_message = "GitHub needs git.owner; Azure DevOps needs git.organization and git.project."
  }
  validation {
    condition     = var.git == null || try(var.git.directory, "") == "" || startswith(try(var.git.directory, ""), "/")
    error_message = "git.directory must start with / (or be empty for the repository root)."
  }
}

variable "pim" {
  description = <<-EOT
    Put persona groups under Privileged Identity Management (PIM for Groups): membership becomes eligible, and
    people activate it for a limited time with MFA and a justification (and approval, if set). Null for no PIM.
    Defaults to the owners group only, since that's where workspace Admin lives. Needs Microsoft Entra ID P2
    or ID Governance licences for the eligible users.

    PIM personas aren't owned by the product owners, or an owner could add themselves as a permanent member
    and skip activation. Their eligible members come from eligible_members (owners defaults to
    owner_object_ids) and are managed here.
  EOT
  type = object({
    personas              = optional(list(string), ["owners"])
    eligible_members      = optional(map(list(string)), {})
    eligibility_duration  = optional(string, "P365D")
    max_activation        = optional(string, "PT8H")
    require_mfa           = optional(bool, true)
    require_justification = optional(bool, true)
    approver_object_ids   = optional(list(string), [])
  })
  default = null

  validation {
    condition     = var.pim == null || contains(["P15D", "P30D", "P90D", "P180D", "P365D"], try(var.pim.eligibility_duration, "P365D"))
    error_message = "pim.eligibility_duration must be P15D, P30D, P90D, P180D or P365D."
  }
}
