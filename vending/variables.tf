variable "capacities" {
  description = "Environment => Fabric capacity ID, shared by every product. One capacity per environment is the recommended isolation."
  type        = map(string)
}

variable "domains" {
  description = <<-EOT
    Business domains, keyed by short name. Optional: leave empty for no domains at all. Domain admins should be
    the business owners or designated experts for that area. A domain with a parent is created as a subdomain
    (subdomains take no admins of their own).
  EOT
  type = map(object({
    display_name     = string
    description      = string
    admin_object_ids = optional(list(string), [])
    parent           = optional(string)
  }))
  default = {}
}

variable "products" {
  description = "Data products to vend, keyed \"<domain>-<product>\", or just \"<product>\" when it has no domain. See modules/fabric-vend for what each field does."
  type = map(object({
    domain            = optional(string)
    product           = string
    description       = string
    owner_object_ids  = list(string)
    workspaces        = optional(map(string))
    persona_roles     = optional(map(map(string)))
    pipelines         = optional(bool, true)
    identity_for_envs = optional(list(string), ["prod"])
    git = optional(object({
      provider_type = string
      connection_id = string
      repository    = string
      owner         = optional(string)
      organization  = optional(string)
      project       = optional(string)
      directory     = optional(string)
      branches      = optional(map(string))
    }))
    pim = optional(object({
      personas              = optional(list(string))
      eligible_members      = optional(map(list(string)))
      eligibility_duration  = optional(string)
      max_activation        = optional(string)
      require_mfa           = optional(bool)
      require_justification = optional(bool)
      approver_object_ids   = optional(list(string))
    }))
  }))

  validation {
    condition     = alltrue([for k, p in var.products : k == (p.domain == null ? p.product : "${p.domain}-${p.product}")])
    error_message = "Key each product \"<domain>-<product>\", or \"<product>\" when it has no domain."
  }
}

variable "deployer_object_id" {
  description = "Object ID of the service principal that promotes content between stages, or null."
  type        = string
  default     = null
}

variable "git_default" {
  description = <<-EOT
    Git settings for every product that doesn't set its own: typically one repository for the whole platform,
    with each product in its own folder (/<name>/<kind>, where <name> is "<domain>-<product>" or "<product>").
    Null to leave Git off unless a product asks for it.
  EOT
  type = object({
    provider_type = string
    connection_id = string
    repository    = string
    owner         = optional(string)
    organization  = optional(string)
    project       = optional(string)
    branches      = optional(map(string))
  })
  default = null
}

variable "pim_default" {
  description = "PIM for Groups settings for every product that doesn't set its own (see modules/fabric-vend). Null for no PIM unless a product asks."
  type = object({
    personas              = optional(list(string), ["owners"])
    eligibility_duration  = optional(string, "P365D")
    max_activation        = optional(string, "PT8H")
    require_mfa           = optional(bool, true)
    require_justification = optional(bool, true)
    approver_object_ids   = optional(list(string), [])
  })
  default = null
}
