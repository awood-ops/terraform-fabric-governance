variable "domain" {
  description = "Short domain name, used in workspace and group names (e.g. \"finance\")."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,19}$", var.domain))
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
