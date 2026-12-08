variable "default_scope_group_ids" {
  description = "Entra security group object IDs for any on-scoped setting not listed in security_groups."
  type        = list(string)
  default     = []
}

variable "security_groups" {
  description = "Per-setting Entra security group object IDs for on-scoped settings, keyed by setting name. Overrides the setting's tenant persona group and default_scope_group_ids."
  type        = map(list(string))
  default     = {}
}

variable "property_values" {
  description = "Values for settings with properties, keyed \"SettingName.PropertyName\". Required wherever postures.json holds an <angle-bracket> placeholder."
  type        = map(string)
  default     = {}
}

variable "excluded_settings" {
  description = "Settings to leave unmanaged even though postures.json has an on/off answer for them, e.g. while you work through a change."
  type        = set(string)
  default     = []
}
