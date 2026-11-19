# What the shared root made: identities, groups, the registry, the admin app.
data "terraform_remote_state" "shared" {
  backend = "azurerm"
  config = {
    storage_account_name = var.tfstate_account
    container_name       = "tfstate"
    key                  = "shared.tfstate"
    use_azuread_auth     = true
  }
}

variable "tfstate_account" {
  description = "The state storage account (from ../backend.hcl; tools/azure_deploy.sh passes it)."
  type        = string
}

locals {
  shared   = data.terraform_remote_state.shared.outputs
  region   = "eus2"
  location = local.shared.location
  rg       = local.shared.resource_groups[var.env].app
  servers  = local.shared.resource_groups[var.env].servers
  id       = { for r in ["service", "migrate", "pull"] : r => local.shared.identities["${var.env}-${r}"] }
  tags     = { project = "qsj", env = var.env, managed_by = "terraform" }
  build    = var.image_tag
  acr      = local.shared.acr_login_server
}


# A short suffix for the names that must be unique across all of Azure (vault, SQL server).
resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

# ── Logs: one workspace for the environment, Container Apps' console and Application Insights ──

resource "azurerm_log_analytics_workspace" "logs" {
  name                = "log-qsj-${var.env}-${local.region}"
  resource_group_name = local.rg
  location            = local.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  # The guard that matters: 5 GB a month is free, and a chatty bug could ingest far more.
  daily_quota_gb = var.log_daily_quota_gb
  tags           = local.tags
}

resource "azurerm_application_insights" "app" {
  name                = "appi-qsj-${var.env}-${local.region}"
  resource_group_name = local.rg
  location            = local.location
  workspace_id        = azurerm_log_analytics_workspace.logs.id
  application_type    = "web"
  # Requests, dependencies and logs: a fifth of them is plenty to see what happens, and cheap.
  sampling_percentage = 20
  tags                = local.tags
}

# ── Key Vault: the Steam Web API key and the token-signing key (set by tools/azure_secrets.sh) ──

data "azurerm_client_config" "me" {}

resource "azurerm_key_vault" "kv" {
  name                       = "kv-qsj-${var.env}-${random_string.suffix.result}"
  resource_group_name        = local.rg
  location                   = local.location
  tenant_id                  = data.azurerm_client_config.me.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
  tags                       = local.tags
}
