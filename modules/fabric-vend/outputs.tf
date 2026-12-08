output "workspace_ids" {
  description = "\"<kind>.<env>\" => workspace ID."
  value       = { for k, w in fabric_workspace.this : k => w.id }
}

output "group_ids" {
  description = "Persona => Entra group object ID."
  value       = { for p, g in azuread_group.persona : p => g.object_id }
}

output "owners_group_id" {
  description = "The owners group, for the domain's contributors or anything else that needs the accountable team."
  value       = try(azuread_group.persona["owners"].object_id, null)
}

output "deployment_pipeline_ids" {
  description = "Workspace kind => deployment pipeline ID."
  value       = { for k, p in fabric_deployment_pipeline.this : k => p.id }
}

output "git_connections" {
  description = "\"<kind>.<env>\" => \"<branch>:<folder>\" for every workspace connected to Git."
  value       = { for ws, g in fabric_workspace_git.this : ws => "${g.git_provider_details.branch_name}:${g.git_provider_details.directory_name}" }
}
