# Read by the environment root (terraform_remote_state) and by the scripts in tools/.

output "tenant_id" {
  value = data.azurerm_client_config.me.tenant_id
}

output "subscription_id" {
  value = data.azurerm_client_config.me.subscription_id
}

output "location" {
  value = var.location
}

output "acr_name" {
  value = azurerm_container_registry.acr.name
}

output "acr_login_server" {
  value = azurerm_container_registry.acr.login_server
}

output "resource_groups" {
  value = { for e in var.envs : e => { app = azurerm_resource_group.env[e].name, servers = azurerm_resource_group.servers[e].name } }
}

output "identities" {
  description = "Per environment and role: id, client_id, principal_id, name."
  value = { for k, v in azurerm_user_assigned_identity.env : k => {
    id = v.id, client_id = v.client_id, principal_id = v.principal_id, name = v.name
  } }
}

output "github_identities" {
  description = "The client ids GitHub's workflows sign in as (repository variables, not secrets)."
  value       = { for k, v in azurerm_user_assigned_identity.gh : k => v.client_id }
}

output "admin_apps" {
  value = { for e in var.envs : e => {
    client_id  = azuread_application.admin[e].client_id
    app_id_uri = "api://qsj-${e}-admin"
  } }
}

output "sql_admin_groups" {
  value = { for e in var.envs : e => { name = azuread_group.sql_admins[e].display_name, object_id = azuread_group.sql_admins[e].object_id } }
}

output "tfstate_account" {
  value = data.azurerm_storage_account.tfstate.name
}
