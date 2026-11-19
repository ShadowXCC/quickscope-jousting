# ── Microsoft Entra ID: the admin apps and the SQL admin groups ──

# The URL each environment's service ended up at, from its own state, so the admin page's sign-in
# can come back to it. Empty until that environment is first applied: apply the environment, then
# this root again (docs/azure/BUILD.md says when).
data "terraform_remote_state" "env" {
  for_each = toset(var.envs)
  backend  = "azurerm"
  config = {
    storage_account_name = data.azurerm_storage_account.tfstate.name
    container_name       = "tfstate"
    key                  = "env-${each.key}.tfstate"
    use_azuread_auth     = true
  }
  defaults = { service_url = "" }
}

resource "random_uuid" "admin_scope" {
  for_each = toset(var.envs)
}

resource "random_uuid" "admin_role" {
  for_each = toset(var.envs)
}

# One app per environment: it is both the API the service protects (its audience) and the client
# the admin page signs in as (a single-page application, so the browser can redeem its own code
# with PKCE and no secret).
resource "azuread_application" "admin" {
  for_each         = toset(var.envs)
  display_name     = "qsj-${each.key}-admin"
  identifier_uris  = ["api://qsj-${each.key}-admin"]
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.me.object_id]

  api {
    requested_access_token_version = 2
    oauth2_permission_scope {
      id = random_uuid.admin_scope[each.key].result
      # Not "admin": Entra wants scope and role values unique across both, ignoring case.
      value                      = "admin.api"
      type                       = "User"
      enabled                    = true
      admin_consent_display_name = "Administer Quickscope Jousting (${each.key})"
      admin_consent_description  = "Use the Quickscope Jousting ${each.key} admin API as the signed-in user."
      user_consent_display_name  = "Administer Quickscope Jousting (${each.key})"
      user_consent_description   = "Use the Quickscope Jousting ${each.key} admin API as you."
    }
  }

  app_role {
    id                   = random_uuid.admin_role[each.key].result
    value                = "Admin"
    display_name         = "Admin"
    description          = "Bans, queues, server caps and test servers."
    allowed_member_types = ["User"]
    enabled              = true
  }

  single_page_application {
    redirect_uris = compact([
      try(data.terraform_remote_state.env[each.key].outputs.service_url, "") == "" ? "" : "${data.terraform_remote_state.env[each.key].outputs.service_url}/admin/",
    ])
  }
}

# The Azure CLI may ask for this scope without a consent prompt: what tools/qsj_admin.sh uses.
resource "azuread_application_pre_authorized" "cli" {
  for_each             = toset(var.envs)
  application_id       = azuread_application.admin[each.key].id
  authorized_client_id = "04b07795-8ddb-461a-bbee-02f9e1bf7b46" # Microsoft Azure CLI
  permission_ids       = [random_uuid.admin_scope[each.key].result]
}

resource "azuread_service_principal" "admin" {
  for_each  = toset(var.envs)
  client_id = azuread_application.admin[each.key].client_id
  # Only accounts given a role may get a token for it at all.
  app_role_assignment_required = true
  owners                       = [data.azuread_client_config.me.object_id]
}

# You are the admin.
resource "azuread_app_role_assignment" "me" {
  for_each            = toset(var.envs)
  app_role_id         = random_uuid.admin_role[each.key].result
  principal_object_id = data.azuread_client_config.me.object_id
  resource_object_id  = azuread_service_principal.admin[each.key].object_id
}

# The SQL server's Entra admin: you, and the migration job's identity. The service's own identity is
# not in it; the migration makes it a database user that can only read and write rows.
resource "azuread_group" "sql_admins" {
  for_each         = toset(var.envs)
  display_name     = "qsj-${each.key}-sql-admins"
  security_enabled = true
  owners           = [data.azuread_client_config.me.object_id]
  members = [
    data.azuread_client_config.me.object_id,
    azurerm_user_assigned_identity.env["${each.key}-migrate"].principal_id,
  ]
}
