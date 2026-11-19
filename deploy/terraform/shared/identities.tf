# ── Managed identities: no passwords anywhere ──
#
# Per environment, three identities, each allowed one job:
#   service  the web service and the janitor: pull its image, read its secrets, create and delete
#            game servers in the servers group (and nowhere else), hand the pull identity to them
#   migrate  the migration job: pull its image, and change the schema (a member of the SQL admin group)
#   pull     a game server: pull its image, nothing more
# They live in the shared group so this root can grant them rights before the environment exists.

locals {
  env_identities = {
    for pair in setproduct(var.envs, ["service", "migrate", "pull"]) :
    "${pair[0]}-${pair[1]}" => { env = pair[0], role = pair[1] }
  }
}

resource "azurerm_user_assigned_identity" "env" {
  for_each            = local.env_identities
  name                = "id-qsj-${each.key}"
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  tags                = merge(local.tags, { env = each.value.env })
}

# Every one of them pulls from the registry.
resource "azurerm_role_assignment" "acr_pull" {
  for_each             = local.env_identities
  scope                = azurerm_container_registry.acr.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.env[each.key].principal_id
}

# The service creates and deletes game servers: in the servers group only.
resource "azurerm_role_assignment" "service_servers" {
  for_each             = toset(var.envs)
  scope                = azurerm_resource_group.servers[each.key].id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.env["${each.key}-service"].principal_id
}

# ...and attaches the pull identity to each one, which takes this role on that identity.
resource "azurerm_role_assignment" "service_assigns_pull" {
  for_each             = toset(var.envs)
  scope                = azurerm_user_assigned_identity.env["${each.key}-pull"].id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.env["${each.key}-service"].principal_id
}

# It reads its two secrets. Scoped to the environment's group, since the vault is made later by
# the environment root (which has no right to grant roles).
resource "azurerm_role_assignment" "service_secrets" {
  for_each             = toset(var.envs)
  scope                = azurerm_resource_group.env[each.key].id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.env["${each.key}-service"].principal_id
}

# You set those secrets (tools/azure_secrets.sh).
resource "azurerm_role_assignment" "me_secrets" {
  for_each             = toset(var.envs)
  scope                = azurerm_resource_group.env[each.key].id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.me.object_id
}

# ── GitHub Actions: OpenID Connect, so no secret is stored in GitHub ──
#
# A workflow asks GitHub for a short-lived token naming the repository, the branch and the workflow
# file, and trades it with Entra for an Azure token as one of these identities. The repository's
# OIDC subject is customised (tools/azure_github.sh) to carry the workflow file, so CI and deploy -
# both run on main - get different identities: CI can read, deploy can change.

locals {
  gh_workflows = {
    ci     = "ci.yml"
    deploy = "deploy.yml"
  }
}

resource "azurerm_user_assigned_identity" "gh" {
  for_each            = local.gh_workflows
  name                = "id-qsj-gh-${each.key}"
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "gh" {
  for_each                  = local.gh_workflows
  name                      = "github-${each.key}-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.gh[each.key].id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  # The customised subject: repo, context (the branch), and the workflow file at that branch.
  subject = "repo:${var.github_subject_repo}:ref:refs/heads/main:job_workflow_ref:${var.github_repo}/.github/workflows/${each.value}@refs/heads/main"
}

# CI: terraform plan against dev, which reads dev's resources, the shared ones and the state.
resource "azurerm_role_assignment" "ci_read" {
  for_each = {
    shared  = data.azurerm_resource_group.shared.id
    dev     = azurerm_resource_group.env["dev"].id
    servers = azurerm_resource_group.servers["dev"].id
  }
  scope                = each.value
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.gh["ci"].principal_id
}

resource "azurerm_role_assignment" "ci_state" {
  scope                = "${data.azurerm_storage_account.tfstate.id}/blobServices/default/containers/tfstate"
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.gh["ci"].principal_id
}

# Deploy: push images, apply an environment, run its migration. Contributor on the app groups only:
# it cannot touch the shared group, grant roles, or reach the game servers.
resource "azurerm_role_assignment" "deploy_env" {
  for_each             = toset(var.envs)
  scope                = azurerm_resource_group.env[each.key].id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.gh["deploy"].principal_id
}

resource "azurerm_role_assignment" "deploy_push" {
  scope                = azurerm_container_registry.acr.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.gh["deploy"].principal_id
}

resource "azurerm_role_assignment" "deploy_shared_read" {
  scope                = data.azurerm_resource_group.shared.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.gh["deploy"].principal_id
}

resource "azurerm_role_assignment" "deploy_state" {
  scope                = "${data.azurerm_storage_account.tfstate.id}/blobServices/default/containers/tfstate"
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.gh["deploy"].principal_id
}

# Attaching an identity to a container app or job is an action on that identity.
resource "azurerm_role_assignment" "deploy_assigns" {
  for_each             = { for k, v in local.env_identities : k => v if v.role != "pull" }
  scope                = azurerm_user_assigned_identity.env[each.key].id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.gh["deploy"].principal_id
}

# dev runs inside prod's Container Apps environment (one per subscription here, M25), so CI's plan of
# dev reads that environment. Reader on it alone, not on prod's group.
resource "azurerm_role_assignment" "ci_read_host_env" {
  scope                = "${azurerm_resource_group.env["prod"].id}/providers/Microsoft.App/managedEnvironments/cae-qsj-prod-eus2"
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.gh["ci"].principal_id
}
