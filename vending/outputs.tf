output "domains" {
  description = "Domain key => domain ID."
  value       = local.domain_ids
}

output "products" {
  description = "Per product: workspace IDs, persona group IDs and deployment pipeline IDs."
  value = {
    for k, m in module.product : k => {
      workspaces = m.workspace_ids
      groups     = m.group_ids
      pipelines  = m.deployment_pipeline_ids
      git        = m.git_connections
    }
  }
}
