output "managed_settings" {
  description = "How many settings this configuration manages."
  value       = length(local.managed)
}

output "unmanaged_settings" {
  description = "Settings listed in postures.json but left alone (decide, excluded, excluded_settings, or a child whose parent isn't managed on)."
  value       = sort([for name in keys(local.postures) : name if !contains(keys(local.managed), name)])
}

output "children_waiting_on_parent" {
  description = "Children left unmanaged because their parent isn't managed on. Fabric rejects updates to them until it is."
  value       = local.blocked_children
}

output "held_off_no_group" {
  description = "On-scoped settings held off because no group has been given yet."
  value       = sort(tolist(local.unscoped))
}
