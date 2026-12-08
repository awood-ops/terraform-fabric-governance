output "managed_settings" {
  description = "How many settings this configuration manages."
  value       = length(local.managed)
}

output "unmanaged_settings" {
  description = "Settings listed in postures.json but deliberately left alone (decide, excluded, or excluded_settings)."
  value       = sort([for name in keys(local.postures) : name if !contains(keys(local.managed), name)])
}
