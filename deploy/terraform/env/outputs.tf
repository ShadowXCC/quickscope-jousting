output "service_url" {
  description = "The service's public URL. The shared root reads it for the admin page's sign-in."
  value       = local.service_url
}

output "key_vault" {
  value = azurerm_key_vault.kv.name
}

output "sql_server" {
  value = azurerm_mssql_server.sql.name
}

output "sql_database_status" {
  value = try(azapi_resource.db.output.properties.status, "")
}

output "migrate_job" {
  value = azurerm_container_app_job.migrate.name
}

output "janitor_job" {
  value = azurerm_container_app_job.janitor.name
}

output "resource_group" {
  value = local.rg
}

output "servers_resource_group" {
  value = local.servers
}

output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.logs.workspace_id
}
