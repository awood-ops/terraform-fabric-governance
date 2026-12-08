variable "capacities" {
  description = "Environment => Fabric capacity ID, shared by every product. One capacity per environment is the recommended isolation."
  type        = map(string)
}

variable "domains" {
  description = <<-EOT
    Business domains, keyed by short name. Domain admins should be the business owners or designated experts
    for that area. A domain with a parent is created as a subdomain (subdomains take no admins of their own).
  EOT
  type = map(object({
    display_name     = string
    description      = string
    admin_object_ids = optional(list(string), [])
    parent           = optional(string)
  }))
}

variable "products" {
  description = "Data products to vend, keyed \"<domain>-<product>\". See modules/fabric-vend for what each field does."
  type = map(object({
    domain            = string
    product           = string
    description       = string
    owner_object_ids  = list(string)
    workspaces        = optional(map(string))
    persona_roles     = optional(map(map(string)))
    pipelines         = optional(bool, true)
    identity_for_envs = optional(list(string), ["prod"])
  }))

  validation {
    condition     = alltrue([for k, p in var.products : k == "${p.domain}-${p.product}"])
    error_message = "Key each product \"<domain>-<product>\"."
  }
}

variable "deployer_object_id" {
  description = "Object ID of the service principal that promotes content between stages, or null."
  type        = string
  default     = null
}
